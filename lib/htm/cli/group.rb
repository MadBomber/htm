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
        base.class_option :config, aliases: "-c", type: :string, banner: "PATH",
                                   desc: "Load configuration from a YAML file"
      end

      # Thor class settings
      module ClassMethods
        def exit_on_failure? = true
      end

      # Load --config before the command runs. Thor runs the root command
      # (db, tags, ...) and then the subcommand; ConfigFile.load loads a path once.
      def invoke_command(*)
        path = options[:config]
        ConfigFile.load(path) if path
        super
      end
    end
  end
end
