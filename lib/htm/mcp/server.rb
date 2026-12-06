# frozen_string_literal: true

require 'logger'
require 'fast_mcp'
require 'ruby_llm'

require_relative '../cli/error_suggestion'
require_relative 'tools'
require_relative 'node_tools'
require_relative 'tag_tools'
require_relative 'entity_tools'
require_relative 'file_tools'
require_relative 'robot_team_tools'
require_relative 'group_tools'
require_relative 'resources'

class HTM
  module MCP
    # Every tool the server registers
    ALL_TOOLS = (TOOLS + NODE_TOOLS + TAG_TOOLS + ENTITY_TOOLS + FILE_TOOLS + ROBOT_TEAM_TOOLS + GROUP_TOOLS).freeze

    # MCP Server setup and lifecycle management
    module Server
      module_function

      def start
        check_database_config!
        verify_database_connection!
        configure_logging!
        configure_htm!

        server = create_server
        register_tools(server)
        register_resources(server)

        server.start
      end

      # Exit with how to configure the database when none is configured (env,
      # --config file, ~/.config/htm/htm.yml or defaults)
      def check_database_config!
        return if HTM.config.database_configured?

        startup_error "Error: Database not configured.",
                      "Set HTM_DATABASE__URL or HTM_DATABASE__NAME, or database.url / database.name",
                      "in a config file (--config FILE or ~/.config/htm/htm.yml).",
                      "Run 'htm env' for details."
      end

      def verify_database_connection!
        HTM::SequelConfig.establish_connection!
        # Quick connectivity test
        HTM.db.execute("SELECT 1")
      rescue => e
        startup_error "Error: Cannot connect to database.", e.message, "",
                      *HTM::CLI::ErrorSuggestion.for_error(e.message)
      end

      # Print +lines+ to stderr, then exit 1. Not warn: it is silent once HTM
      # sets $VERBOSE to nil, and stdout belongs to the MCP protocol
      def startup_error(*lines)
        $stderr.puts(*lines) # rubocop:disable Style/StderrPuts
        exit 1
      end

      def configure_logging!
        # IMPORTANT: MCP uses STDIO for JSON-RPC communication.
        # ALL logging must go to STDERR to avoid corrupting the protocol.
        @stderr_logger = Logger.new($stderr)
        @stderr_logger.level = Logger::INFO
        @stderr_logger.formatter = proc do |severity, datetime, _progname, msg|
          "[MCP #{severity}] #{datetime.strftime('%H:%M:%S')} #{msg}\n"
        end

        # Silent logger for RubyLLM/HTM internals (prevents STDOUT corruption)
        @silent_logger = Logger.new(IO::NULL)

        # Configure RubyLLM to not log to STDOUT (corrupts MCP protocol)
        RubyLLM.configure do |config|
          config.logger = @silent_logger
        end

        # Set logger for MCP session
        Session.attach_logger(@stderr_logger)
      end

      def configure_htm!
        HTM.configure do |config|
          # Job backend now comes from config (defaults to :fiber)
          # Use HTM_JOB__BACKEND=inline or config file to override
          config.logger = @silent_logger  # Silent logging for MCP
        end
      end

      def create_server
        FastMcp::Server.new(
          name:    'htm-memory-server',
          version: HTM::VERSION
        )
      end

      def register_tools(server)
        ALL_TOOLS.each { |tool| server.register_tool(tool) }
      end

      def register_resources(server)
        RESOURCES.each { |resource| server.register_resource(resource) }
      end
    end
  end
end
