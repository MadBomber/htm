# frozen_string_literal: true

# Sets up the bundle, the database and the models, then loads HTM.
#
# HTM_SERVICE__NAME picks another copy of the database: with "htmatlas" it is
# htmatlas_pubmed.

atlas_gemfile = File.expand_path('Gemfile', __dir__)
if defined?(Bundler) && ENV['BUNDLE_GEMFILE'] != atlas_gemfile
  # Started from htm's bundle ("bundle exec", asgard), which has no Sinatra
  require 'bundler'
  Bundler.with_unbundled_env do
    exec({ 'BUNDLE_GEMFILE' => atlas_gemfile }, RbConfig.ruby, File.expand_path($PROGRAM_NAME), *ARGV)
  end
end
ENV['BUNDLE_GEMFILE'] = atlas_gemfile
require 'bundler/setup'

EXAMPLES_ENV = 'pubmed' unless defined?(EXAMPLES_ENV)
ENV['EXAMPLES_MODELS'] ||= 'qwen'
# The shell may point at another database for other work; this example has one of its own
ENV['HTM_DATABASE__URL'] = "postgresql://#{ENV.fetch('USER', nil)}@localhost:5432/#{ENV['HTM_SERVICE__NAME'] || 'htm'}_pubmed"
require_relative '../examples_helper'

HTM.configure do |config|
  config.domain.profiles = %w[biomedical]
  config.entity.enabled = false      # what the robots note down is not analysed again
  config.proposition.enabled = false
  config.recall_log.enabled = true   # the Memory view shows what was asked
  config.job.backend = :thread       # a request does not wait for the jobs it starts
end
HTM.logger.level = Logger::WARN
RubyLLM.logger.level = Logger::WARN # it writes whole prompts otherwise
