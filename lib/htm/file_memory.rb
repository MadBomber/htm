# frozen_string_literal: true

class HTM
  # HTM's file API: loads text files into long-term memory as chunked nodes,
  # lists the nodes loaded from a file, and unloads them. Mixed into HTM;
  # relies on the host's @long_term_memory, @working_memory and
  # #update_robot_activity.
  module FileMemory
    # Load a single file into long-term memory
    #
    # Reads a text-based file (starting with markdown), chunks it by paragraph,
    # and stores each chunk as a node. YAML frontmatter is parsed and stored on
    # the file source (HTM::Models::FileSource#frontmatter), not in chunk text.
    #
    # @param path [String] Path to file
    # @param force [Boolean] Force re-sync even if mtime unchanged
    # @return [Hash] Result with keys:
    #   - :file_path [String] Absolute path to file
    #   - :chunks_created [Integer] Number of new chunks created
    #   - :chunks_updated [Integer] Number of existing chunks updated
    #   - :chunks_deleted [Integer] Number of chunks soft-deleted
    #   - :skipped [Boolean] True if file was unchanged and skipped
    #
    # @example Load a markdown file
    #   result = htm.load_file('/path/to/doc.md')
    #   # => { file_path: '/path/to/doc.md', chunks_created: 5, ... }
    #
    # @example Force re-sync even if unchanged
    #   result = htm.load_file('/path/to/doc.md', force: true)
    #
    def load_file(path, force: false)
      result = markdown_loader.load_file(path, force:)

      update_robot_activity unless result[:skipped]
      result
    end

    # Load all matching files from a directory into long-term memory
    #
    # @param path [String] Directory path
    # @param pattern [String] Glob pattern
    # @param force [Boolean] Force re-sync even if unchanged
    # @return [Array<Hash>] Results for each file
    #
    # @example Load all markdown files recursively
    #   results = htm.load_directory('/path/to/docs')
    #
    # @example Load only top-level markdown files
    #   results = htm.load_directory('/path/to/docs', pattern: '*.md')
    #
    def load_directory(path, pattern: '**/*.md', force: false)
      results = markdown_loader.load_directory(path, pattern:, force:)

      # Update activity if any files were processed
      update_robot_activity if results.any? { !it[:skipped] && !it[:error] }
      results
    end

    # Get all nodes loaded from a specific file
    #
    # @param file_path [String] Path to the source file
    # @return [Array<HTM::Models::Node>] Nodes from this file, ordered by chunk_position
    #
    # @example
    #   nodes = htm.nodes_from_file('/path/to/doc.md')
    #   nodes.each { |node| puts node.content }
    #
    def nodes_from_file(file_path)
      source = file_source(file_path)
      source ? HTM::Models::Node.from_source(source.id).all : []
    end

    # Unload a file (soft-delete all its chunks and remove source record
    # in one transaction)
    #
    # @param file_path [String] Path to the source file
    # @return [Integer] Number of nodes soft-deleted
    #
    # @example
    #   count = htm.unload_file('/path/to/doc.md')
    #   puts "Unloaded #{count} chunks"
    #
    def unload_file(file_path)
      source = file_source(file_path)
      return 0 unless source

      # Capture the ids of the chunks and their propositions before unload!
      # soft-deletes them, so we can evict those that are gone from working
      # memory (mirrors #forget).
      chunk_ids = source.nodes_dataset.select_map(:id)
      node_ids  = chunk_ids + HTM::Forgetting.candidates(chunk_ids).select_map(:id)

      count = source.unload!
      @long_term_memory.clear_cache!

      @working_memory.remove_all(HTM::Models::Node.missing_ids(node_ids))

      update_robot_activity
      count
    end

    private

    def markdown_loader = HTM::Loaders::MarkdownLoader.new(self)

    def file_source(file_path) = HTM::Models::FileSource.by_path(file_path).first
  end
end
