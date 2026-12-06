# frozen_string_literal: true

class HTM
  class CLI < Thor
    # Mixed into the command classes that work on memory (recall, remember,
    # htm wm, htm tags search, ...): the shared --robot/--json/--verbose
    # options and the console that runs each command.
    module MemoryCommand
      def self.included(base) = base.extend(ClassMethods)

      # Option declarations shared by the memory commands
      module ClassMethods
        # --robot, --json and --verbose for the next command
        def memory_options
          option :robot, aliases: "-r", banner: "NAME", desc: "Robot to act as (default: $HTM_ROBOT_NAME or htm_cli)"
          option :json, type: :boolean, desc: "Print JSON instead of text"
          option :verbose, type: :boolean, desc: "Log HTM's activity to stderr"
        end

        # --full for the next command, which lists memories
        def full_option = option(:full, type: :boolean, desc: "Print whole contents instead of one-line previews")

        # --yes for the next command, which asks before deleting for good
        def yes_option = option(:yes, aliases: "-y", type: :boolean, desc: "Don't ask for confirmation")

        # --limit for the next command
        def limit_option(default) = option(:limit, aliases: "-l", type: :numeric, default:, desc: "Maximum results")
      end

      private

      # Yield the named HTM::Admin::MemoryCommands console, set up from the
      # command's options and any +settings+ of that console's own. An HTM
      # error, or a bad argument value (an unknown strategy, an unparseable
      # time), ends the command with its message.
      def memory_console(name, **settings)
        htm_task do |admin|
          commands = admin::MemoryCommands
          commands.log_to_stderr!(options[:verbose] ? Logger::DEBUG : Logger::WARN)
          yield commands.const_get(name).new(robot: options[:robot], json: options[:json],
                                             full: options[:full], assume_yes: options[:yes], **settings)
        rescue ArgumentError, HTM::ValidationError => e
          raise admin::Error, e.message
        end
      end

      # Command-line ids as Integers
      #
      # @raise [HTM::Admin::Error] for one that isn't a positive integer
      def node_ids(args)
        raise HTM::Admin::Error, "Error: give at least one node ID" if args.empty?

        args.map { node_id(it) }
      end

      def node_id(arg)
        id = Integer(arg, exception: false)
        raise HTM::Admin::Error, "Error: not a node ID: #{arg}" unless id&.positive?

        id
      end

      # The text a command works on: its words, or stdin (see MemoryCommands.read_text)
      def text_from(words) = HTM::Admin::MemoryCommands.read_text(words)

      def metadata_option = HTM::Admin::MemoryCommands.parse_metadata(options[:metadata])

      # The node ids an array option (--supersedes, --evidence) names; none when it is absent
      def node_ids_option(name) = Array(options[name]).map { node_id(it) }
    end
  end
end
