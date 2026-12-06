# frozen_string_literal: true

require_relative "version"
require_relative "cli/group"
require_relative "cli/environment"
require_relative "cli/db"
require_relative "cli/enrich"
require_relative "cli/entities"
require_relative "cli/files"
require_relative "cli/robots"
require_relative "cli/tags"
require_relative "cli/working_memory"
require_relative "cli/memory"

class HTM
  # The htm command line (bin/htm). `htm mcp` starts the MCP server; the
  # other commands work on memory from the terminal. HTM itself loads only
  # when a command needs it, so `htm help` stays fast.
  #
  # @example
  #   HTM::CLI.start(%w[db stats])
  #
  class CLI < Thor
    include Group

    map %w[-v --version] => :version

    desc "mcp", "Start the MCP server on stdio (for Claude Desktop and other MCP clients)"
    long_desc <<~DESC
      Start HTM's MCP server, speaking JSON-RPC on stdin/stdout. MCP clients
      launch it; for Claude Desktop add to ~/.config/claude/claude_desktop_config.json:

      {
        "mcpServers": {
          "htm-memory": {
            "command": "htm",
            "args": ["mcp"],
            "env": { "HTM_DATABASE__URL": "postgresql://postgres@localhost:5432/htm_development" }
          }
        }
      }
    DESC
    def mcp
      require_relative "../htm"
      require_relative "mcp/server"
      HTM::MCP::Server.start
    end

    desc "config", "Print the default configuration (YAML), a starting point for a --config file"
    def config = puts(File.read(File.expand_path("config/defaults.yml", __dir__)))

    desc "env", "List the environment variables that configure HTM"
    def env = puts(ENVIRONMENT_HELP)

    desc "version", "Show the HTM version"
    def version = puts("htm #{HTM::VERSION}")

    desc "db SUBCOMMAND", "Database: create, setup, migrate, verify, stats, console, purge_all, ..."
    subcommand "db", Db

    desc "enrich SUBCOMMAND", "Node enrichment: process pending embeddings, tags, entities and propositions"
    subcommand "enrich", Enrich

    desc "entities SUBCOMMAND", "Entities: list, show, nodes, related, report, graph, add, remove, merge, alias, delete, rebuild, ..."
    subcommand "entities", Entities

    desc "files SUBCOMMAND", "File loading: load, load_dir, list, info, unload, sync, stats"
    subcommand "files", Files

    desc "robots SUBCOMMAND", "Robots: list those sharing memory; run the maintenance teams (work, once, status)"
    subcommand "robots", Robots

    desc "tags SUBCOMMAND", "Tags: list, search, popular, pairs, nodes, topic, tree, export, graph, rebuild, ..."
    subcommand "tags", Tags

    desc "wm SUBCOMMAND", "Working memory: list, context, clear"
    subcommand "wm", WorkingMemory
  end
end
