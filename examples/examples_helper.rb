# frozen_string_literal: true

# Examples Helper - Ensures all examples use the htm_examples database
#
# This file must be required at the top of every example file before loading HTM.
# It enforces database isolation to prevent examples from polluting development
# or production databases.
#
# Usage:
#   require_relative 'examples_helper'  # For files in examples/
#   require_relative '../examples_helper'  # For files in examples/subdirectory/
#
# This sets:
#   - HTM_ENV=examples
#   - HTM_DATABASE__URL to point to htm_examples database
#
# An example with a database of its own defines EXAMPLES_ENV before requiring
# this file: 'pubmed' gives HTM_ENV=pubmed and htm_pubmed. The name must be an
# environment of the bundled defaults.yml.
#
# Before running examples:
#   1. Create the examples database: createdb htm_examples
#   2. Set up schema: HTM_ENV=examples bundle exec htm db setup
#   3. Run example: ruby examples/01_basic_usage.rb

# Run directly (./01_basic_usage.rb), an example uses the repo's bundle so
# gems resolve as Gemfile.lock pins them, as `bundle exec` would. The apps
# with their own Gemfile (08, 12) already run under their bundle.
unless defined?(Bundler)
  ENV["BUNDLE_GEMFILE"] ||= File.expand_path("../Gemfile", __dir__)
  require "bundler/setup"
end

$LOAD_PATH.unshift File.expand_path("../lib", __dir__)

# Set examples environment BEFORE loading HTM
# This is critical because HTM::Config reads environment at load time
# ('examples' has its own section in the bundled defaults.yml)
examples_env = defined?(EXAMPLES_ENV) ? EXAMPLES_ENV : 'examples'
ENV['HTM_ENV'] = examples_env

# Build examples database name from service name + environment
# Uses HTM_SERVICE__NAME env var if set, otherwise defaults to 'htm'
service_name = ENV['HTM_SERVICE__NAME'] || 'htm'
examples_db_name = "#{service_name}_#{examples_env}"

# Safety check: Refuse to run examples against non-examples databases
# Database name must end with _examples (e.g., htm_examples, myapp_examples)
if ENV['HTM_DATABASE__URL'] && !ENV['HTM_DATABASE__URL'].include?("_#{examples_env}")
  abort <<~ERROR
    SAFETY CHECK FAILED: Examples must run against an examples database!

    HTM_DATABASE__URL is set to: #{ENV['HTM_DATABASE__URL']}

    This does not appear to be an examples database (must contain '_#{examples_env}').
    Running examples against development or production databases can corrupt data.

    To fix, either:
      1. Unset HTM_DATABASE__URL and let this helper configure it
      2. Set: export HTM_DATABASE__URL="postgresql://#{ENV['USER']}@localhost:5432/#{examples_db_name}"

  ERROR
end

# ALWAYS use the examples database - never allow examples to run against other databases
examples_db_url = "postgresql://#{ENV['USER']}@localhost:5432/#{examples_db_name}"
ENV['HTM_DATABASE__URL'] = examples_db_url

# Load HTM first
require "uri"
require "htm"
require_relative "00_common" # ExampleModels: the model setup, chosen with --models or EXAMPLES_MODELS

begin
  EXAMPLE_MODELS = ExampleModels.selected
  ExampleModels.roles(EXAMPLE_MODELS)
rescue ArgumentError => e
  abort "ERROR: #{e.message}"
end

# Configure HTM for the examples environment, so the examples behave the
# same whatever a user or project config file says
HTM.configure do |config|
  ExampleModels.apply(config, EXAMPLE_MODELS)

  # Use inline job backend for CLI examples (clearer console output)
  # Rails/Sinatra apps should override this in their initializers to use :fiber or :active_job
  config.job.backend = :inline unless defined?(Rails)

  # Set log level for examples
  config.log_level = :info

  # Disable telemetry for examples
  config.telemetry_enabled = false
end

# Module with helper methods for examples
module ExamplesHelper
  # Reset examples database if --reset flag is present in ARGV
  #
  # Drops and recreates the examples database, then runs all migrations.
  # Removes --reset from ARGV so downstream option parsers are unaffected.
  #
  # @return [void]
  def self.reset_if_requested!
    return unless ARGV.delete('--reset')

    db_name = HTM.config.expected_database_name
    puts "Resetting examples database '#{db_name}'..."

    HTM::SequelConfig.disconnect! if HTM::SequelConfig.db

    conn_args = pg_connection_args(ENV.fetch('HTM_DATABASE__URL'))
    abort "ERROR: Failed to drop '#{db_name}'" unless system('dropdb', *conn_args, '--if-exists', db_name)
    abort "ERROR: Failed to create '#{db_name}'" unless system('createdb', *conn_args, db_name)

    set_up_schema

    puts "Database reset complete."
    puts
  end

  # Creates the examples database and its schema when the server does not
  # have it. An existing database is left as it is.
  #
  # @return [void] exits with an error when it cannot be created
  def self.create_database_if_missing!
    db_name   = HTM.config.expected_database_name
    conn_args = pg_connection_args(ENV.fetch('HTM_DATABASE__URL'))
    return if database_names(conn_args).include?(db_name)

    puts "Creating database '#{db_name}'..."
    abort "ERROR: Failed to create '#{db_name}'" unless system('createdb', *conn_args, db_name)
    set_up_schema
  end

  # @param conn_args [Array<String>] see .pg_connection_args
  # @return [Array<String>] the server's databases; none when psql cannot list them
  def self.database_names(conn_args)
    IO.popen(['psql', *conn_args, '-lqtA', '-F', '|'], err: File::NULL, &:read).lines.map { it.split('|').first.to_s.strip }
  rescue Errno::ENOENT
    []
  end

  # Runs the migrations and loads the models
  def self.set_up_schema
    HTM::SequelConfig.establish_connection!(load_models: false)
    HTM::Database.setup
    HTM::SequelConfig.ensure_models_loaded!
  end

  # Host, port and user flags for psql/createdb/dropdb, taken from the
  # database URL so they reach the same server HTM connects to
  #
  # @param url [String] PostgreSQL connection URL
  # @return [Array<String>]
  def self.pg_connection_args(url)
    uri = URI.parse(url)
    args = []
    args.push('-h', uri.host) if uri.host
    args.push('-p', uri.port.to_s) if uri.port
    args.push('-U', URI.decode_uri_component(uri.user)) if uri.user
    args
  end

  # Why the database cannot be used
  #
  # Sequel connects in threads, and Ruby prints the backtrace of a thread
  # that fails; that is off during the check, as the error is returned.
  #
  # @return [String, nil] the error's class and message; nil when the database is ready
  def self.database_error
    return 'No database is configured' unless HTM.config.database_configured?

    report = Thread.report_on_exception
    Thread.report_on_exception = false
    HTM::SequelConfig.establish_connection!
    'The connection test failed' unless HTM::SequelConfig.connected?
  rescue StandardError => e
    "#{e.class}: #{e.message.strip}"
  ensure
    Thread.report_on_exception = report unless report.nil?
  end

  # Check if database is available and configured
  #
  # @return [Boolean] true if database is ready
  def self.database_ready? = database_error.nil?

  # Verify database is ready or print the error and how to fix it
  #
  # @return [void] exits with error if database not ready
  def self.require_database!
    error = database_error
    abort database_help(error) if error
  end

  # @param error [String] what database_error returned
  # @return [String] the error, then the steps that usually fix it
  def self.database_help(error)
    <<~HELP
      ERROR: Examples database not ready.

      #{error}

      If the database, a table or a column is missing, create the database
      and apply any new migrations (existing data is kept):
        asgard examples setup

      Then run the example again.
    HELP
  end

  # Print a section header
  #
  # @param title [String] section title
  def self.section(title)
    border = "=" * (title.size + 6)
    puts
    puts border
    puts "== #{title} =="
    puts border
    puts
  end

  # Print a success message
  #
  # @param message [String] success message
  def self.success(message)
    puts "[OK] #{message}"
  end

  # Print an info message
  #
  # @param message [String] info message
  def self.info(message)
    puts "[..] #{message}"
  end

  # Print environment info
  def self.print_environment
    puts "Environment: #{HTM.config.environment}"
    puts "Database: #{HTM.config.actual_database_name}"
    puts "Job Backend: #{HTM.config.job.backend}"
    puts "Models: #{ExampleModels.describe(EXAMPLE_MODELS)}"
  end
end
