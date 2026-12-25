# frozen_string_literal: true

require 'forwardable'
require 'yaml'
require 'digest'

require_relative '../namespace'
require_relative 'chunk_sync'
require_relative 'document_frontmatter'

class HTM
  module Loaders
    # Markdown file loader
    #
    # Loads markdown files into HTM long-term memory with support for:
    # - YAML frontmatter parsing (stored on the file source, not in chunk text)
    # - Markdown-aware chunking that cuts at headings, paragraphs and sentence ends
    # - Re-sync on file changes (via mtime comparison)
    # - Duplicate detection via content_hash
    #
    # @example Load a single file
    #   loader = MarkdownLoader.new(htm)
    #   result = loader.load_file('/path/to/doc.md')
    #   # => { file_path: '/path/to/doc.md', chunks_created: 5, ... }
    #
    # @example Load a directory
    #   results = loader.load_directory('/path/to/docs', pattern: '**/*.md')
    #
    class MarkdownLoader
      extend Forwardable

      FRONTMATTER_REGEX = /\A---\s*\n(.*?)\n---\s*\n/m
      MAX_FILE_SIZE = 10 * 1024 * 1024  # 10 MB maximum file size

      # load_file's force flag => how to sync the file
      SYNC_POLICIES = { true => :sync_file, false => :sync_file_if_changed }.freeze

      # A file read from disk, ready to sync into memory
      Document = Data.define(:path, :content, :mtime, :size, :file_hash) do
        # @param path [String] expanded path of the file
        # @param content [String] the file's text
        # @return [Document]
        def self.read(path, content)
          stat = File.stat(path)
          new(path:, content:, mtime: stat.mtime, size: stat.size, file_hash: Digest::SHA256.hexdigest(content))
        end

        # @param source [HTM::Models::FileSource] the file's last recorded sync
        # @return [Boolean] whether the content or mtime changed since that sync
        def changed_since?(source) = source.file_hash != file_hash || source.needs_sync?(mtime)

        # @return [Hash] FileSource columns describing this version of the file
        def source_attributes = { file_hash:, mtime:, file_size: size }
      end

      # @param htm_instance [HTM] The HTM instance to use for storing nodes
      # @param chunk_size [Integer] Maximum characters per chunk (default: from config)
      # @param chunk_overlap [Integer] Character overlap between chunks (default: from config)
      def initialize(htm_instance, chunk_size: nil, chunk_overlap: nil)
        @htm = htm_instance
        @chunker = MarkdownChunker.new(
          chunk_size: chunk_size,
          chunk_overlap: chunk_overlap
        )
      end

      # Load a single markdown file into long-term memory
      #
      # @param path [String] Path to markdown file
      # @param force [Boolean] Force re-sync even if mtime and content are unchanged
      # @return [Hash] Load result with keys:
      #   - :file_path [String] Absolute path to file
      #   - :chunks_created [Integer] Number of new chunks created
      #   - :chunks_updated [Integer] Number of existing chunks updated
      #   - :chunks_deleted [Integer] Number of chunks soft-deleted
      #   - :skipped [Boolean] True if file was unchanged and skipped
      #
      def load_file(path, force: false)
        expanded_path = validate_file_path!(path)
        document = Document.read(expanded_path, read_file_content(expanded_path, path))
        send(SYNC_POLICIES.fetch(force, :sync_file_if_changed), document)
      end

      # Load all matching files from a directory
      #
      # @param path [String] Directory path
      # @param pattern [String] Glob pattern (default: '**/*.md')
      # @param force [Boolean] Force re-sync even if unchanged
      # @return [Array<Hash>] Results for each file
      #
      def load_directory(path, pattern: '**/*.md', force: false)
        expanded_path = File.expand_path(path)

        unless File.exist?(expanded_path)
          raise ArgumentError, "Directory not found: #{path}"
        end

        unless File.directory?(expanded_path)
          raise ArgumentError, "Not a directory: #{path}"
        end

        files = Dir.glob(File.join(expanded_path, pattern))

        files.map do |file_path|
          load_file(file_path, force: force)
        rescue StandardError => e
          { file_path: file_path, error: e.message, skipped: false }
        end
      end

      # Loading writes sources, nodes and entities: all in the namespace of the HTM instance
      HTM::Namespace::Bound.wrap(self, %i[load_file load_directory])

      # @!method namespace
      #   @return [String]
      def_delegator :@htm, :namespace

      private

      # Sync a file unless it is unchanged since its last sync
      def sync_file_if_changed(document)
        source = find_source(document)
        return skipped_result(document.path) if source && !document.changed_since?(source)

        sync_file(document, source)
      end

      # Sync a file's chunks and record the sync on its file source
      def sync_file(document, source = find_source(document))
        screen_secrets!(document)
        frontmatter, body = extract_frontmatter(document.content)
        # The frontmatter is kept on the file source only: in chunk text it
        # would be embedded, tagged and split into propositions as if it
        # were part of the document
        chunks = @chunker.chunk_with_metadata(body)

        path = document.path
        source = DocumentFrontmatter.store(source || HTM::Models::FileSource.new(file_path: path), frontmatter)
        result = ChunkSync.new(@htm, source, file_time: file_time(frontmatter, document)).call(chunks)
        source.update(**document.source_attributes, last_synced_at: Time.now)
        DocumentFrontmatter.link(@htm, source)
        result.merge(file_path: path, file_source_id: source.id, skipped: false)
      end

      # In write_gate.mode strict, refuse a file that holds a secret before any
      # of its chunks is stored (warn mode logs and stamps chunk by chunk)
      #
      # @raise [HTM::RejectedError] naming the file and the labels, never the secret
      def screen_secrets!(document)
        return unless HTM.config.write_gate_mode == :strict

        HTM::WriteGate.screen(document.content, scope: HTM::WriteGate.file_scope, subject: "File #{document.path}")
      end

      def find_source(document) = HTM::Models::FileSource.first(file_path: document.path)

      # When a file's content happened: its frontmatter date, else its mtime
      #
      # @return [Hash] occurred_at:, time_source:
      def file_time(frontmatter, document)
        dated = frontmatter_date(frontmatter['date'])
        dated ? { occurred_at: dated, time_source: 'frontmatter' } : { occurred_at: document.mtime, time_source: 'file' }
      end

      # @return [Time, nil] a frontmatter date: as a Time; nil when absent or unreadable
      def frontmatter_date(date)
        date && HTM::EventTime.coerce(date, 'date')
      rescue ArgumentError
        nil
      end

      def skipped_result(path)
        { file_path: path, chunks_created: 0, chunks_updated: 0, chunks_deleted: 0, skipped: true }
      end

      def validate_file_path!(path)
        expanded = File.expand_path(path)
        raise ArgumentError, "File not found: #{path}"   unless File.exist?(expanded)
        raise ArgumentError, "Not a file: #{path}"       unless File.file?(expanded)
        size = File.size(expanded)
        if size > MAX_FILE_SIZE
          raise ArgumentError, "File too large: #{path} (#{size} bytes). Maximum size is #{MAX_FILE_SIZE} bytes (10 MB)."
        end
        expanded
      end

      def read_file_content(expanded_path, path)
        File.read(expanded_path, encoding: 'UTF-8')
      rescue Encoding::InvalidByteSequenceError, Encoding::UndefinedConversionError
        content = File.read(expanded_path, encoding: 'BINARY')
        HTM.logger.warn "File #{path} has non-UTF-8 encoding, some characters may be replaced"
        content.encode('UTF-8', invalid: :replace, undef: :replace, replace: '?')
      end

      # Extract YAML frontmatter from content
      #
      # @param content [String] File content
      # @return [Array(Hash, String)] Frontmatter hash and body string
      #
      def extract_frontmatter(content)
        match = content.match(FRONTMATTER_REGEX)

        if match
          yaml_content = match[1]
          body = content[match.end(0)..]

          begin
            frontmatter = YAML.safe_load(yaml_content, permitted_classes: [Date, Time, Symbol])
            frontmatter = {} unless frontmatter.is_a?(Hash)
            # Convert symbol keys to strings
            frontmatter = frontmatter.transform_keys(&:to_s)
          rescue Psych::Exception
            frontmatter = {}
          end
        else
          frontmatter = {}
          body = content
        end

        [frontmatter, body]
      end
    end
  end
end
