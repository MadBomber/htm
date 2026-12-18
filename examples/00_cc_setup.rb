#!/usr/bin/env ruby
# frozen_string_literal: true

# Gets the Claude Code CLI ready for the examples: checks that `claude` is
# installed and logged in, lists the HTM roles that use the claude_code
# provider, and asks each of their models for a one-word reply, so a
# problem shows up here instead of as failed tag or proposition jobs.
#
# The claude_code provider (the ruby_llm-providers-claude_code gem) runs
# `claude -p` for every completion and uses whatever login Claude Code has;
# it reads no API key. It is chat only: embeddings come from another
# provider (LM Studio in the claude_code setup, see 00_common.rb), and the
# robot teams, which need RubyLLM tools, cannot use it.
#
# Prerequisites:
#   The Claude Code CLI on your PATH (https://claude.com/claude-code), logged in
#   (`claude auth login`, or `claude setup-token` and CLAUDE_CODE_OAUTH_TOKEN
#   for unattended runs)
#
# Usage:
#   ruby examples/00_cc_setup.rb --models claude_code         # asks before the test replies
#   ruby examples/00_cc_setup.rb --models claude_code --yes   # tests without asking
#   ruby examples/00_lms_setup.rb --models claude_code        # then LM Studio, for the embeddings
#
# The models come from HTM's configuration as the examples see it, after
# the model setup chosen in 00_common.rb is applied.

require_relative 'examples_helper' # first: it switches to the repo bundle and applies the model setup
require 'json'
require 'open3'

# Plans and runs the Claude Code setup. The planning methods are pure; the
# CLI and the test reply are passed in, so each step can be tested on its own.
module CcSetup
  # HTM's chat roles, in the order they are reported. Embedding is not
  # one: the provider cannot make embeddings.
  ROLES = %i[tag proposition entity robots].freeze

  # Roles whose unset provider and model fall back to the tag settings
  TAG_FALLBACK = %i[entity robots].freeze

  # The prompt that checks a model answers
  PING_PROMPT = 'Reply with the single word OK.'

  # Environment variables that authenticate the CLI without a login
  TOKEN_VARS = %w[CLAUDE_CODE_OAUTH_TOKEN ANTHROPIC_API_KEY].freeze

  module_function

  # The claude_code models HTM uses, with the roles that use each
  #
  # @param config [HTM::Config]
  # @return [Hash{String => Array<Symbol>}] model id => roles
  def wanted_models(config)
    ROLES.each_with_object(Hash.new { |hash, key| hash[key] = [] }) do |role, models|
      provider, model = role_model(config, role)
      models[model] << role if provider.to_s == 'claude_code' && model
    end
  end

  # @return [Array(String, String)] provider and model of +role+; entity
  #   and robots fall back to the tag provider and model
  def role_model(config, role)
    section = config.public_send(role)
    return [section.provider, section.model] unless TAG_FALLBACK.include?(role)

    [section.provider || config.tag.provider, section.model || config.tag.model]
  end

  # @return [Boolean] true when embeddings are set to claude_code, which cannot make them
  def embedding_misconfigured?(config) = config.embedding.provider.to_s == 'claude_code'

  # @param status [Hash] `claude auth status --json`
  # @param env [Hash{String => String}]
  # @return [Boolean] true when the CLI can authenticate
  def authenticated?(status, env = ENV)
    status['loggedIn'] == true || TOKEN_VARS.any? { !env[it].to_s.empty? }
  end

  # @return [Boolean] true when +reply+ is the answer PING_PROMPT asks for
  def ok_reply?(reply) = reply.to_s.strip.delete('.').casecmp?('ok')

  # The first line of an error message, for a one-line report
  def short_error(error) = error.message.to_s.lines.first.to_s.strip

  # The `claude` CLI
  class Claude
    def available? = !version.nil?

    # @return [String, nil] `claude --version`, nil when it does not run
    def version
      output, status = Open3.capture2('claude', '--version', err: File::NULL)
      status.success? ? output.strip : nil
    rescue SystemCallError
      nil
    end

    # @return [Hash] `claude auth status --json`; empty when it cannot be read
    def auth_status
      output, _status = Open3.capture2('claude', 'auth', 'status', '--json', err: File::NULL)
      JSON.parse(output)
    rescue JSON::ParserError, SystemCallError
      {}
    end

    # Asks +model+ for PING_PROMPT through HTM's claude_code provider, the
    # path the tag and proposition jobs take
    #
    # @return [String] the reply
    def ping(model)
      HTM.config.configure_ruby_llm(:claude_code)
      RubyLLM.chat(model:, provider: :claude_code).ask(PING_PROMPT).content.to_s
    end
  end
end

# The script: report and act on each step
class CcSetupRun
  def initialize(claude: CcSetup::Claude.new, config: HTM.config, assume_yes: ARGV.include?('--yes'))
    @claude = claude
    @config = config
    @wanted = CcSetup.wanted_models(config)
    @assume_yes = assume_yes
  end

  def run
    abort 'The claude CLI was not found. Install Claude Code: https://claude.com/claude-code' unless @claude.available?

    puts "\nClaude Code: #{@claude.version}"
    warn_embedding
    print_plan
    return print_nothing_to_do if @wanted.empty?

    check_login
    ping_models
  end

  private

  def warn_embedding
    return unless CcSetup.embedding_misconfigured?(@config)

    puts <<~WARN

      WARNING: embedding.provider is claude_code, which cannot make embeddings.
      Embedding jobs will fail; use the claude_code setup, which keeps them in LM Studio.
    WARN
  end

  def print_plan
    puts "Model setup: #{ExampleModels.describe(EXAMPLE_MODELS)}"
    return if @wanted.empty?

    puts "\nHTM's Claude Code models:"
    @wanted.each { |model, roles| puts "  #{model}  (#{roles.join(', ')})" }
  end

  def print_nothing_to_do
    puts <<~NOTE

      No HTM role uses the claude_code provider; nothing to do.
      Choose the claude_code setup: --models claude_code, or
      EXAMPLES_MODELS=claude_code (see examples/00_common.rb).
    NOTE
  end

  def check_login
    status = @claude.auth_status
    return puts("Login: #{status.fetch('authMethod', 'token')}") if CcSetup.authenticated?(status)

    abort <<~ERROR

      Claude Code is not logged in. Sign in with:
        claude auth login
      or, for unattended runs, create a token with `claude setup-token`
      and export CLAUDE_CODE_OAUTH_TOKEN.
    ERROR
  end

  def ping_models
    puts "\nEach test reply is one short Claude Code session (a few seconds)."
    return puts('Skipped the test replies; run with --yes, or answer y.') unless confirmed?('Ask each model to reply?')

    results = @wanted.keys.to_h { [it, ping(it)] }
    print_summary(results)
    exit 1 unless results.values.all?(&:nil?)
  end

  # @return [String, nil] nil when the model replied OK, else what went wrong
  def ping(model)
    puts "\nAsking #{model}..."
    reply = @claude.ping(model)
    CcSetup.ok_reply?(reply) ? nil : "unexpected reply: #{reply.strip[0, 60]}"
  rescue StandardError => e
    CcSetup.short_error(e)
  end

  def confirmed?(question)
    return true if @assume_yes
    return false unless $stdin.tty?

    print "#{question} (y/N) "
    %w[y yes].include?($stdin.gets.to_s.strip.downcase)
  end

  def print_summary(results)
    puts "\nModels:"
    results.each { |model, error| puts "  #{error ? '[FAILED]' : '[OK]    '} #{model}#{"  #{error}" if error}" }
    puts <<~NOTE

      Every completion runs `claude -p` in the current directory with your
      Claude Code settings, hooks and MCP servers, so expect seconds per
      call rather than milliseconds. Embeddings still come from LM Studio:
      run 00_lms_setup.rb with the same --models.
    NOTE
  end
end

CcSetupRun.new.run if __FILE__ == $PROGRAM_NAME
