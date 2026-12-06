# frozen_string_literal: true

require_relative "support"
require_relative "config_file"

class HTM
  class CLI < Thor
    # Mixed into every HTM::CLI command class: the shared helpers, a
    # non-zero exit status on failure, and the -c/--config option.
    module Group
      def self.included(base)
        base.include Support
        base.extend ClassMethods
        base.check_unknown_options!
        base.class_option :config, aliases: "-c", type: :string, banner: "PATH",
                                   desc: "Load configuration from a YAML file"
      end

      # Thor class settings
      module ClassMethods
        def exit_on_failure? = true
      end

      # Load --config before the command runs. Thor runs the root command
      # (db, tags, ...) and then the subcommand; ConfigFile.load loads a path once.
      # A setting HTM's configuration rejects (HTM_JOB__BACKEND=bogus) ends
      # the command with its message and exit status 1 instead of a backtrace.
      def invoke_command(*)
        path = options[:config]
        ConfigFile.load(path) if path
        super
      rescue StandardError => e
        raise unless configuration_error?(e)

        # Not warn: it is silent once HTM sets $VERBOSE to nil
        $stderr.puts "Configuration error: #{e.message}", ErrorSuggestion::FALLBACK.lines # rubocop:disable Style/StderrPuts
        exit 1
      end

      private

      # Whether +error+ is anyway_config refusing a setting (its class is only there once HTM is loaded)
      def configuration_error?(error) = defined?(Anyway::Config::ValidationError) && error.is_a?(Anyway::Config::ValidationError)
    end
  end
end
