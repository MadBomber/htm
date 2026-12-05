#!/usr/bin/env ruby
# frozen_string_literal: true

# Gets LM Studio ready for the examples: starts its server, downloads the
# models HTM is configured to use, and loads them all.
#
# Why load them up front: HTM runs embedding, tag and proposition jobs at
# the same time (any job backend but :inline). LM Studio's "Only Keep Last
# JIT Loaded Model" setting (Developer > Server Settings; on by default)
# keeps one on-demand model at a time, so those jobs unload each other's
# model and fail with "Model is unloaded". Models loaded with `lms load`
# are never evicted, so after this script they all stay loaded.
#
# Prerequisites:
#   LM Studio (https://lmstudio.ai), which installs the `lms` CLI
#
# Usage:
#   ruby examples/00_lms_setup.rb          # asks before downloading
#   ruby examples/00_lms_setup.rb --yes    # downloads without asking
#
# The models come from HTM's configuration (embedding, tag, proposition
# and robots; robots default to the tag model), as the examples see it.

require_relative 'examples_helper' # first: it switches to the repo bundle
require 'json'
require 'open3'

# Plans and runs the LM Studio setup. The planning methods are pure; LMS
# (the `lms` CLI) is passed in, so each step can be tested on its own.
module LmsSetup
  # HTM's model settings, in the order they are reported
  ROLES = %i[embedding tag proposition robots].freeze

  module_function

  # The LM Studio models HTM uses, with the roles that use each
  #
  # @param config [HTM::Config]
  # @return [Hash{String => Array<Symbol>}] model key => roles
  def wanted_models(config)
    ROLES.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |role, models|
      provider, model = role_model(config, role)
      models[model] << role if provider.to_s == 'lms' && model
    end
  end

  # @return [Array(String, String)] provider and model of +role+; the
  #   robots fall back to the tag provider and model
  def role_model(config, role)
    section = config.public_send(role)
    return [section.provider, section.model] unless role == :robots

    [section.provider || config.tag.provider, section.model || config.tag.model]
  end

  # The name `lms get` downloads a model by. LM Studio lists embedding
  # models with a "text-embedding-" prefix the catalog does not use.
  def download_name(model_key) = model_key.delete_prefix('text-embedding-')

  # @return [Array<String>] the wanted models not in +available+
  def missing(wanted, available) = wanted - available

  # The `lms load` command for +model_key+, served under that same id
  def load_command(model_key) = ['lms', 'load', model_key, '--identifier', model_key, '-y']

  # The `lms` CLI
  class LMS
    def available?
      system('lms', '--version', out: File::NULL, err: File::NULL)
    end

    def server_running?
      JSON.parse(capture('lms', 'server', 'status', '--json')).fetch('running', false)
    rescue JSON::ParserError
      false
    end

    # @return [Array<String>] model keys downloaded
    def downloaded = models('ls')

    # @return [Array<String>] model keys loaded in memory
    def loaded = models('ps')

    def run(*command) = system(*command)

    private

    def models(command) = JSON.parse(capture('lms', command, '--json')).map { it['modelKey'] }

    def capture(*command)
      output, _status = Open3.capture2(*command, err: File::NULL)
      output
    end
  end
end

# The script: report and act on each step
class LmsSetupRun
  def initialize(lms: LmsSetup::LMS.new, config: HTM.config, assume_yes: ARGV.include?('--yes'))
    @lms = lms
    @wanted = LmsSetup.wanted_models(config)
    @assume_yes = assume_yes
  end

  def run
    abort "The lms CLI was not found. Install LM Studio from https://lmstudio.ai" unless @lms.available?

    print_plan
    return puts("\nNo HTM model is served by LM Studio; nothing to do.") if @wanted.empty?

    start_server
    download_missing
    load_unloaded
    print_summary
  end

  private

  def print_plan
    puts "\nHTM's LM Studio models:"
    @wanted.each { |model, roles| puts "  #{model}  (#{roles.join(', ')})" }
  end

  def start_server
    return puts("\nServer: running") if @lms.server_running?

    puts "\nServer: starting..."
    @lms.run('lms', 'server', 'start') or abort 'Could not start the LM Studio server'
  end

  def download_missing
    missing = LmsSetup.missing(@wanted.keys, @lms.downloaded)
    return puts('Downloads: none needed') if missing.empty?

    puts "\nNot downloaded: #{missing.join(', ')}"
    return puts('Skipped downloading; run with --yes, or answer y.') unless confirmed?('Download them now?')

    missing.each do |model|
      @lms.run('lms', 'get', LmsSetup.download_name(model), '-y') or abort "Download failed: #{model}"
    end
  end

  def load_unloaded
    unloaded = LmsSetup.missing(@wanted.keys, @lms.loaded) & @lms.downloaded
    return puts('Loaded: all already in memory') if unloaded.empty?

    unloaded.each do |model|
      puts "\nLoading #{model}..."
      @lms.run(*LmsSetup.load_command(model)) or abort "Could not load #{model}"
    end
  end

  def confirmed?(question)
    return true if @assume_yes
    return false unless $stdin.tty?

    print "#{question} (y/N) "
    %w[y yes].include?($stdin.gets.to_s.strip.downcase)
  end

  def print_summary
    loaded = @lms.loaded
    puts "\nLoaded now:"
    @wanted.each_key { |model| puts "  #{loaded.include?(model) ? '[OK]     ' : '[MISSING]'} #{model}" }
    puts <<~NOTE

      Loaded with `lms load`, these stay in memory until you unload them
      (`lms unload --all`), so HTM's concurrent jobs never evict each other.
      If you also let LM Studio load models on demand, turn off "Only Keep
      Last JIT Loaded Model" in Developer > Server Settings; no lms command
      changes it.
    NOTE
  end
end

LmsSetupRun.new.run if __FILE__ == $PROGRAM_NAME
