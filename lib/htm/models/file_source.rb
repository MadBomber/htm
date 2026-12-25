# frozen_string_literal: true

require_relative 'namespaced'

class HTM
  module Models
    # FileSource model - tracks loaded source files
    #
    # Represents a file that has been loaded into HTM with its metadata.
    # Each file can have multiple associated nodes (chunks).
    #
    class FileSource < Sequel::Model(:file_sources)
      # Tolerance for mtime comparison to avoid false positives from
      # precision differences between filesystem and database timestamps
      DELTA_TIME = 5  # seconds

      # Associations
      one_to_many :nodes, class: 'HTM::Models::Node', key: :source_id

      # Plugins
      include Namespaced

      plugin :validation_helpers
      plugin :timestamps, update_on_create: true

      # Validations
      def validate
        super
        validates_presence :file_path
        validates_unique(:file_path) { it.in_namespace(namespace) }
      end

      # Dataset methods (scopes)
      dataset_module do
        def by_path(path)
          where(file_path: File.expand_path(path))
        end

        def stale
          where(Sequel.lit('mtime < last_synced_at'))
        end

        def recently_synced
          order(Sequel.desc(:last_synced_at))
        end
      end

      keep_to_namespace

      # Check if file needs re-sync based on mtime
      #
      # @param current_mtime [Time, nil] Current file modification time
      # @return [Boolean] true if file needs re-sync
      #
      def needs_sync?(current_mtime = nil)
        return true if mtime.nil?
        return true unless File.exist?(file_path)

        current_mtime ||= File.mtime(file_path)
        (current_mtime.to_i - mtime.to_i).abs > DELTA_TIME
      end

      # Get ordered chunks from this file
      #
      # @return [Array<Node>] Nodes ordered by chunk_position
      #
      def chunks
        nodes_dataset.order(:chunk_position).all
      end

      # Alias for nodes_dataset - used for consistency with "chunks" terminology
      #
      # @return [Sequel::Dataset] Dataset of nodes from this file
      #
      def chunks_dataset
        nodes_dataset
      end

      # Keep what an annotator answered about this file
      #
      # @param annotator [String]
      # @param id [String] the document id it was asked about
      # @param annotations [Array<Hash>]
      # @return [void]
      def keep_annotations(annotator, id, annotations)
        update(annotations: self.annotations.to_h.merge(annotator => { 'id' => id, 'annotations' => annotations }))
      end

      # Extract tags from frontmatter
      #
      # @return [Array<String>] Tag names from frontmatter 'tags' field
      #
      def frontmatter_tags
        Array(frontmatter_value(:tags)).map(&:to_s)
      end

      # Get title from frontmatter
      #
      # @return [String, nil] Title from frontmatter
      #
      def title = frontmatter_value(:title)

      # Get author from frontmatter
      #
      # @return [String, nil] Author from frontmatter
      #
      def author = frontmatter_value(:author)

      # Look up a frontmatter key; String and Symbol keys are equivalent
      #
      # @param key [Symbol, String] Frontmatter key
      # @return [Object, nil] The value, or nil when absent or frontmatter is not a hash
      #
      def frontmatter_value(key) = frontmatter_data[key.to_s]

      # Soft delete all chunks from this file and the propositions extracted
      # from them, cascading to their robot_nodes and node_tags
      #
      # @return [Integer] Number of chunks soft-deleted
      #
      def soft_delete_chunks!
        HTM::Models::Node.soft_delete_chunks(nodes_dataset.select_map(:id))
      end

      # Soft delete all chunks and delete this source record in one
      # transaction, so a failure leaves both in place
      #
      # @return [Integer] Number of chunks soft-deleted
      #
      def unload!
        db.transaction do
          count = soft_delete_chunks!
          delete
          count
        end
      end

      # Frontmatter as a Hash with String keys. Sequel::Postgres::JSONBHash
      # delegates to a Hash without inheriting from it, so it is accepted
      # explicitly.
      #
      # @return [Hash{String => Object}] Frontmatter, or an empty Hash when it
      #   is not hash-shaped
      #
      def frontmatter_data
        case frontmatter
        when Hash, Sequel::Postgres::JSONHashBase then frontmatter.to_hash.transform_keys(&:to_s)
        else {}
        end
      end
    end
  end
end
