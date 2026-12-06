# frozen_string_literal: true

require_relative 'tool'
require_relative '../admin'

class HTM
  module MCP
    # Helpers shared by the file tools
    module FileSupport
      private

      def sync_state(source) = HTM::Admin::FileCommands.sync_state(source)

      def find_source(path) = HTM::Admin::FileCommands.find_source(path)

      def find_source!(path) = find_source(path) || raise(HTM::NotFoundError, "No file loaded from #{path}")

      def source_summary(source)
        {
          id:             source.id,
          file_path:      source.file_path,
          file_size:      source.file_size,
          chunk_count:    source.chunks_dataset.count,
          sync_state:     sync_state(source).to_s,
          last_synced_at: source.last_synced_at&.iso8601
        }
      end

      # A file's chunk nodes in file order, as truncated node summaries with their position
      def chunk_entries(source)
        chunks = source.chunks_dataset.eager(:tags).order(:chunk_position).all
        chunks.zip(node_summaries(chunks, content_limit: 200)).map { |chunk, summary| { **summary, position: chunk.chunk_position } }
      end

      def load_result(result)
        result.slice(:file_path, :file_source_id, :chunks_created, :chunks_updated,
                     :chunks_deleted, :skipped, :error).compact
      end
    end

    # Tool: Load a markdown file into memory
    class LoadFileTool < Tool
      include FileSupport

      description "Load a markdown file into long-term memory: chunk it, store each chunk as a memory " \
                  "and track the file for re-sync. Unchanged files are skipped unless force is true."

      arguments do
        required(:path).filled(:string).description("Path to the markdown file (relative to the server's working directory or absolute)")
        optional(:force).filled(:bool).description("Reload even if the file has not changed (default: false)")
      end

      def call(path:, force: false)
        log_info "LoadFileTool called: path=#{path.inspect}, force=#{force}"

        guarded { success(**load_result(session_htm.load_file(path, force:))) }
      end
    end

    # Tool: Load a directory of markdown files into memory
    class LoadDirectoryTool < Tool
      include FileSupport

      description "Load every matching markdown file in a directory (recursively) into long-term memory"

      arguments do
        required(:path).filled(:string).description("Directory path")
        optional(:pattern).filled(:string).description("Glob pattern for the files (default: '**/*.md')")
        optional(:force).filled(:bool).description("Reload files even if unchanged (default: false)")
      end

      def call(path:, pattern: '**/*.md', force: false)
        log_info "LoadDirectoryTool called: path=#{path.inspect}, pattern=#{pattern.inspect}, force=#{force}"

        guarded do
          results = session_htm.load_directory(path, pattern:, force:).map { load_result(it) }
          failed, loaded = results.partition { it[:error] }

          success(path:, pattern:, totals: HTM::Admin::FileCommands.load_totals(loaded),
                  errors: failed.size, files: results)
        end
      end
    end

    # Tool: List loaded files
    class ListFilesTool < Tool
      include FileSupport

      read_only!
      description "List the files loaded into memory with their chunk counts and sync state " \
                  "('synced', 'needs_sync' or 'missing')"

      arguments do
      end

      def call
        log_info "ListFilesTool called"

        guarded do
          files = HTM::Models::FileSource.order(:file_path).all.map { source_summary(it) }

          success(count: files.length, files:)
        end
      end
    end

    # Tool: Details of one loaded file
    class FileInfoTool < Tool
      include FileSupport

      read_only!
      description "Show a loaded file's details: frontmatter, sync state and (optionally) its chunks"

      arguments do
        required(:path).filled(:string).description("Path the file was loaded from")
        optional(:include_chunks).filled(:bool).description("Include the chunk nodes (default: true)")
      end

      def call(path:, include_chunks: true)
        log_info "FileInfoTool called: path=#{path.inspect}"

        guarded do
          source = find_source!(path)
          chunks = include_chunks ? chunk_entries(source) : nil

          success(file: { **source_summary(source), frontmatter: source.frontmatter_data,
                          frontmatter_tags: source.frontmatter_tags }, chunks:)
        end
      end
    end

    # Tool: Unload a file from memory
    class UnloadFileTool < Tool
      include FileSupport

      destructive!
      description "Unload a file: soft-delete its chunks and forget the file source"

      arguments do
        required(:path).filled(:string).description("Path the file was loaded from")
      end

      def call(path:)
        log_info "UnloadFileTool called: path=#{path.inspect}"

        guarded do
          file_path = find_source!(path).file_path

          success(file_path:, chunks_deleted: session_htm.unload_file(file_path))
        end
      end
    end

    # Tool: Reload changed files
    class SyncFilesTool < Tool
      include FileSupport

      description "Reload every loaded file that changed on disk; reports synced, unchanged and missing files"

      arguments do
      end

      def call
        log_info "SyncFilesTool called"

        guarded do
          report = { synced: [], skipped: [], missing: [] }
          HTM::Models::FileSource.order(:file_path).all.each { sync(it, report) }

          success(**report.transform_values(&:length), files: report)
        end
      end

      private

      def sync(source, report)
        path = source.file_path
        case sync_state(source)
        when :missing then report[:missing] << path
        when :synced  then report[:skipped] << path
        else report[:synced] << load_result(session_htm.load_file(path))
        end
      end
    end

    # File loading tools for registration
    FILE_TOOLS = [
      LoadFileTool,
      LoadDirectoryTool,
      ListFilesTool,
      FileInfoTool,
      UnloadFileTool,
      SyncFilesTool
    ].freeze
  end
end
