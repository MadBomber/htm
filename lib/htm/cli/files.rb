# frozen_string_literal: true

# HTM file loading tasks: htm files SUBCOMMAND
#
#   htm files load docs/guide.md [--force]
#   htm files load_dir docs/ ["**/*.md"] [--force]
#   htm files sync

require_relative "group"

class HTM
  class CLI < Thor
    # The file commands (htm files SUBCOMMAND): load markdown files into memory and keep them in sync
    class Files < Thor
      include Group

      desc "load PATH", "Load a markdown file into long-term memory"
      option :force, type: :boolean, default: false, desc: "Reload even if the file hasn't changed"
      def load(path) = htm_task { it::FileCommands.load(path, force: options[:force]) }

      desc "load_dir PATH [PATTERN]", "Load every file matching PATTERN (default **/*.md) under PATH"
      option :force, type: :boolean, default: false, desc: "Reload even if a file hasn't changed"
      def load_dir(path, pattern = "**/*.md") = htm_task { it::FileCommands.load_dir(path, pattern:, force: options[:force]) }

      desc "list", "List all loaded files"
      def list = htm_task { it::FileCommands.list }

      desc "info PATH", "Show details for a loaded file"
      def info(path) = htm_task { it::FileCommands.info(path) }

      desc "unload PATH", "Unload a file from memory (soft deletes its chunks)"
      def unload(path) = htm_task { it::FileCommands.unload(path) }

      desc "sync", "Reload every loaded file that changed on disk"
      def sync = htm_task { it::FileCommands.sync }

      desc "stats", "Show file loading statistics"
      def stats = htm_task { it::FileCommands.stats }
    end
  end
end
