# frozen_string_literal: true

class HTM
  module Loaders
    # Syncs a file's chunks into long-term memory for one file source
    #
    # Chunks whose content is already stored for the source are refreshed in
    # place (position, cursor, undeleted), new chunks become nodes through
    # HTM#remember, and nodes whose chunk left the file are soft-deleted.
    #
    # @example
    #   ChunkSync.new(htm, source).call(chunker.chunk_with_metadata(body))
    #   # => { chunks_created: 2, chunks_updated: 1, chunks_deleted: 0 }
    #
    class ChunkSync
      # One chunk of the file: its stripped text, position (0-indexed) and
      # character offset in the original file
      Chunk = Data.define(:content, :position, :cursor)

      # @param htm [HTM] memory that stores new chunks
      # @param source [HTM::Models::FileSource] the file the chunks came from
      # @param file_time [Hash] occurred_at: and time_source: for new chunks
      #   that state no time of their own (the frontmatter date or file mtime)
      def initialize(htm, source, file_time: {})
        @htm = htm
        @file_time = file_time
        @source = source
        @existing_by_hash = self.class.existing_chunks(source.id)
      end

      # Nodes already loaded from a source, by content hash
      #
      # @param source_id [Integer, nil] the file source's id (nil when unsaved)
      # @return [Hash{String => HTM::Models::Node}] including soft-deleted
      #   nodes; an active node wins over a deleted one with the same hash
      #
      def self.existing_chunks(source_id)
        nodes = source_id ? HTM::Models::Node.with_deleted.where(source_id:).all : []
        nodes.sort_by { it.deleted_at ? 0 : 1 }.to_h { [it.content_hash, it] }
      end

      # Node metadata with a chunk cursor merged in
      #
      # @param metadata [Hash, nil] current node metadata
      # @param cursor [Integer] Character offset in original file
      # @return [Hash]
      #
      def self.with_cursor(metadata, cursor) = metadata.to_h.merge('cursor' => cursor)

      # A new chunk node's metadata: its cursor only (the file path is on the
      # source, not duplicated here)
      #
      # @param cursor [Integer, nil] character offset in the original file
      # @return [Hash]
      #
      def self.chunk_metadata(cursor) = cursor ? { 'cursor' => cursor } : {}

      # Column changes that bring a stored chunk node up to date
      #
      # @param node [HTM::Models::Node] node already holding the chunk
      # @param chunk [Chunk] the chunk as it is now in the file
      # @return [Hash] changes to apply (empty when the node is current)
      #
      def self.chunk_changes(node, chunk)
        position = chunk.position
        cursor = chunk.cursor
        metadata = node.metadata
        changes = {}
        changes[:chunk_position] = position if node.chunk_position != position
        changes[:deleted_at] = nil if node.deleted_at
        changes[:metadata] = with_cursor(metadata, cursor) if metadata&.dig('cursor') != cursor
        changes
      end

      # Bring a stored chunk node up to date. A new cursor is merged into
      # the metadata the database holds now, not written back with the
      # metadata the sync read earlier: stamps written since then
      # (metadata.enrichment, metadata.robot_review) stay.
      #
      # @param node [HTM::Models::Node] node already holding the chunk
      # @param chunk [Chunk] the chunk as it is now in the file
      # @return [Hash] the changes applied (empty when the node was current)
      #
      def self.refresh(node, chunk)
        changes = chunk_changes(node, chunk)
        store_columns(node, changes.except(:metadata))
        store_cursor(node.id, chunk.cursor) if changes.key?(:metadata)
        changes
      end

      # Write column changes to a stored chunk node, restoring it first when
      # they undelete it
      #
      # @param node [HTM::Models::Node]
      # @param columns [Hash] chunk_position: and/or deleted_at:
      # @return [void]
      #
      def self.store_columns(node, columns)
        return if columns.empty?

        HTM::Models::Node.with_deleted[node.id].restore! if columns.key?(:deleted_at)
        node.update(columns)
      end

      # Set a stored node's cursor, leaving the rest of its metadata as the
      # database has it
      #
      # @param node_id [Integer]
      # @param cursor [Integer, nil] character offset in the original file
      # @return [Integer] rows updated
      #
      def self.store_cursor(node_id, cursor)
        HTM.db[:nodes].where(id: node_id).update(
          metadata: Sequel.lit("COALESCE(metadata, '{}'::jsonb) || jsonb_build_object('cursor', ?::integer)", cursor)
        )
      end

      # Sync the chunks
      #
      # @param chunks [Array<Hash>] New chunks with :text and :cursor keys
      # @return [Hash] :chunks_created, :chunks_updated and :chunks_deleted counts
      #
      def call(chunks)
        counts  = { chunks_created: 0, chunks_updated: 0 }
        matched = Set.new
        chunks.each_with_index do |chunk_data, position|
          outcome = sync_chunk(chunk_data, position, matched)
          counts[outcome] += 1 if outcome
        end
        counts.merge(chunks_deleted: soft_delete_removed(matched))
      end

      private

      # Sync one chunk: refresh the node that already holds it, or create one
      #
      # @param matched [Set<String>] content hashes of the stored chunks still in the file (added to)
      # @return [Symbol, nil] :chunks_created, :chunks_updated, or nil when nothing changed
      #
      def sync_chunk(chunk_data, position, matched)
        content = chunk_data[:text].strip
        return if content.empty?

        chunk = Chunk.new(content:, position:, cursor: chunk_data[:cursor])
        chunk_hash = HTM::Models::Node.generate_content_hash(content)
        existing = @existing_by_hash[chunk_hash]
        if existing
          matched << chunk_hash
          :chunks_updated if self.class.refresh(existing, chunk).any?
        elsif create_node(chunk)
          :chunks_created
        end
      end

      # Soft-delete stored chunks no longer in the file, with their propositions
      #
      # @param matched [Set<String>] content hashes of the stored chunks still in the file
      # @return [Integer] number of chunks soft-deleted
      #
      def soft_delete_removed(matched)
        removed = @existing_by_hash.reject { |content_hash, node| matched.include?(content_hash) || node.deleted_at }.values
        HTM::Models::Node.soft_delete_chunks(removed.map(&:id))
      end

      # Create a node for a chunk
      #
      # @return [HTM::Models::Node, nil] The created node, or the stored duplicate
      #
      def create_node(chunk)
        # remember gives the node its embedding and tag jobs; the block runs
        # before they are queued, so they know which file the node is from
        node = nil
        @htm.remember(chunk.content, metadata: self.class.chunk_metadata(chunk.cursor),
                                     status: :extracted, gate: HTM::WriteGate.file_scope, session: nil) { node = place(HTM::Models::Node[it], chunk) }
        node
      rescue Sequel::UniqueConstraintViolation
        adopt_duplicate(chunk)
      end

      # Record where in the file a new node is from
      #
      # @param node [HTM::Models::Node]
      # @return [HTM::Models::Node]
      #
      def place(node, chunk)
        node.update(source_id: @source.id, chunk_position: chunk.position,
                    **(node.time_source == 'recorded' ? @file_time : {}))
      end

      # The node already holding a chunk's content (another source's, or no
      # source's); one with no source is linked to this one
      #
      # @return [HTM::Models::Node, nil]
      #
      def adopt_duplicate(chunk)
        existing = HTM::Models::Node.find_by_content(chunk.content)
        link_unsourced(existing, chunk) if existing && !existing.source_id
        existing
      end

      # Link a node that has no source to this one, merging in the cursor
      def link_unsourced(node, chunk)
        cursor = chunk.cursor
        metadata = node.metadata
        metadata = self.class.with_cursor(metadata, cursor) if cursor
        node.update(source_id: @source.id, chunk_position: chunk.position, metadata:)
      end
    end
  end
end
