# frozen_string_literal: true

require 'digest'
require_relative 'namespaced'
require_relative 'nearest_nodes'

class HTM
  module Models
    # Node model - represents a memory node (conversation message)
    #
    # Nodes are globally unique by content (via content_hash) and can be
    # linked to multiple robots through the robot_nodes join table.
    #
    class Node < Sequel::Model(:nodes)
      # pgvector distance operators by metric name; anything else is cosine (<=>)
      DISTANCE_OPERATORS = { "euclidean" => "<->", "l2" => "<->", "inner_product" => "<#>" }.freeze
      # nodes.id, qualified so it stays unambiguous in joins
      ID = Sequel[:nodes][:id]

      # Dataset methods (scopes), also available as Node class methods
      module Scopes
        def active
          where(deleted_at: nil)
        end

        def by_robot(robot_id)
          join(:robot_nodes, node_id: :id).where(robot_nodes__robot_id: robot_id)
        end

        def recent
          order(Sequel.desc(:created_at))
        end

        # Nodes whose event span [occurred_at, occurred_until] overlaps the range
        def in_timeframe(start_time, end_time)
          HTM::SearchFilters.build(timeframe: start_time..end_time).conditions(table_alias: 'nodes')
                            .reduce(self) { |scope, condition| scope.where(Sequel.lit(condition)) }
        end

        # Nodes whose state was true at +time+: valid from (or occurred) at or
        # before it, and not invalidated by then
        def current_at(time)
          where(Sequel.lit(HTM::SearchFilters.build(as_of: time).conditions(table_alias: 'nodes').first))
        end

        # Nodes remembered in a session, in that order
        #
        # @param id [String]
        # @return [Sequel::Dataset]
        #
        def in_session(id)
          where(session_id: id).order(:created_at, ID)
        end

        # Oldest event first
        def chronological
          order(:occurred_at, :id)
        end

        def with_embeddings
          exclude(embedding: nil)
        end

        # Nodes with at least one active (not soft-deleted) tag link
        def with_tags
          where(HTM::Models::NodeTag.where(Sequel[:node_tags][:node_id] => ID).select(1).exists)
        end

        # Nodes with any of the given ids
        def with_ids(ids)
          where(ID => ids)
        end

        # The given ids with no node in this dataset
        def missing_ids(ids)
          ids - with_ids(ids).select_map(ID)
        end

        def from_source(source_id)
          where(source_id: source_id).order(:chunk_position)
        end

        # Proposition scopes: a proposition is an extracted node that is not a file chunk
        def propositions
          where(epistemic_status: 'extracted', source_id: nil)
        end

        def non_propositions
          exclude(epistemic_status: 'extracted', source_id: nil)
        end

        # Propositions the propositions job stored: each carries a
        # derived_from link made by that job. A file chunk, or a node
        # remembered with status extracted, is not one.
        def extracted_propositions = where(ID => HTM::Models::NodeLink.proposition_ids)

        # Every node but those the propositions job stored
        def not_extracted_propositions = exclude(ID => HTM::Models::NodeLink.proposition_ids)

        # Nodes with any of the given epistemic statuses (see HTM::Epistemics::STATUSES)
        def with_status(*statuses)
          where(epistemic_status: statuses.flatten.map(&:to_s))
        end

        # Nodes extracted from any of the given source nodes (derived_from links)
        #
        # @param ids [Array<Integer>] Source node ids
        #
        def from_sources(ids)
          derived = HTM::Models::NodeLink.of_kind(:derived_from).where(to_node_id: ids).select(:from_node_id)
          with_ids(derived)
        end

        # Ids of the nodes the propositions in this dataset were extracted from
        #
        # @return [Array<Integer>] distinct derived_from targets
        #
        def proposition_source_ids
          HTM::Models::NodeLink.of_kind(:derived_from)
                               .where(from_node_id: propositions.select(ID))
                               .distinct
                               .select_map(:to_node_id)
        end

        # Nodes mentioning any of the given entities, under any name: each
        # entity's whole family (itself and everything merged into it) counts
        #
        # @param entities [Entity, Integer, Array<Entity, Integer>] entities or their ids
        #
        def mentioning(entities)
          where(ID => HTM::Models::NodeEntity.for_entities(entities).select(:node_id))
        end

        # Nodes with no history link retiring them (a plain forget, not a
        # supersede, merge or archive)
        def unretired
          retired = HTM::Models::NodeLink.where(
            Sequel.|(
              Sequel.&({ kind: 'supersedes' }, { to_node_id: ID }),
              Sequel.&({ kind: %w[merged_into archived_into] }, { from_node_id: ID })
            )
          )
          exclude(retired.select(1).exists)
        end

        # Soft delete scopes
        def deleted
          # unfiltered drops the default deleted_at IS NULL scope
          unfiltered.exclude(deleted_at: nil)
        end

        def with_deleted
          unfiltered
        end

        def deleted_before(time)
          deleted.where { deleted_at < time }
        end

        # Find nearest neighbors by vector similarity
        #
        # @param column [Symbol] Column containing the embedding (typically :embedding)
        # @param query_embedding [Array<Numeric>] Query vector to find neighbors for
        # @param distance [String] Distance metric ("cosine", "euclidean", "inner_product")
        # @return [Sequel::Dataset] Dataset ordered by distance with neighbor_distance column
        #
        def nearest_neighbors(column, query_embedding, distance: "cosine")
          return where(Sequel.lit('1=0')) unless query_embedding.is_a?(Array) && query_embedding.any?

          vector_str = HTM::SqlBuilder.sanitize_embedding(query_embedding)

          operator = DISTANCE_OPERATORS.fetch(distance.to_s, "<=>")

          # Return dataset with distance calculation
          select_all(:nodes)
            .select_append(Sequel.lit("(#{column} #{operator} ?::sparsevec) AS neighbor_distance", vector_str))
            .exclude(column => nil)
            .order(Sequel.lit("#{column} #{operator} ?::sparsevec", vector_str))
        end

        # The nearest neighbors, as many as were asked for or as there are
        # (.nearest_neighbors with a limit can find fewer, see NearestNodes)
        #
        # @param column [Symbol] (see #nearest_neighbors)
        # @param query_embedding [Array<Numeric>]
        # @param limit [Integer] most nodes
        # @param distance [String]
        # @return [Array<Node>] nearest first
        #
        def nearest(column, query_embedding, limit:, distance: "cosine")
          NearestNodes.new(neighbors: nearest_neighbors(column, query_embedding, distance:), limit:).all
        end
      end

      # Vector similarity over a node's embedding
      module VectorSimilarity
        # Find nearest neighbors to this node's embedding
        #
        # @param limit [Integer] number of neighbors to return (default: 10)
        # @param distance [String] distance metric ("cosine" (default), "euclidean", "inner_product")
        # @return [Array<Node>] ordered by distance (closest first)
        #
        def nearest_neighbors(limit: 10, distance: "cosine")
          query_embedding = embedding
          return [] if query_embedding.nil? || query_embedding.empty?

          self.class.exclude(id: id).nearest(:embedding, query_embedding, limit: limit.to_i, distance:)
        end

        # Accessor for neighbor_distance, the column both nearest_neighbors
        # methods add to the SELECT
        def neighbor_distance
          values[:neighbor_distance]
        end

        # Get embedding as an Array (handles both String and Array storage)
        # Note: The `embedding` getter already returns Array, this is an alias for compatibility
        #
        # @return [Array<Float>, nil] The embedding vector as an array
        #
        def embedding_array
          embedding
        end

        # Calculate cosine similarity to another embedding or node
        #
        # @param other [Array, Node] query embedding vector or another Node
        # @return [Float] similarity score (0.0 to 1.0, higher is more similar)
        #
        def similarity_to(other)
          query_embedding = other.is_a?(Node) ? other.embedding_array : other
          return nil unless embedding_array && query_embedding

          # Handle query_embedding given as sparsevec text
          query_embedding = HTM::SqlBuilder.parse_embedding(query_embedding) if query_embedding.is_a?(String)

          unless query_embedding.is_a?(Array) && query_embedding.all? { |v| v.is_a?(Numeric) && v.finite? }
            return nil
          end

          vector_str = HTM::SqlBuilder.sanitize_embedding(query_embedding)

          result = self.class.db.fetch(
            "SELECT 1 - (embedding <=> ?::sparsevec) AS similarity FROM nodes WHERE id = ?",
            vector_str, id
          ).first

          result&.[](:similarity)&.to_f
        end
      end

      # Whoever stores a new embedding on a node (the embedding job, a
      # rebuild), the node records what it was made with (HTM::EmbeddingProfile)
      module EmbeddingRecord
        def around_update
          replaced = changed_columns.include?(:embedding) && !values[:embedding].nil?
          super
          HTM::EmbeddingProfile.record(id) if replaced
        end
      end

      # Soft deletion that cascades to the node's robot_nodes and node_tags
      module SoftDeletion
        # Soft delete - mark node as deleted without removing from database.
        # The propositions extracted from it stay: this is how a merge,
        # supersede or archive retires a node. To forget a memory, use
        # HTM#forget (HTM::Forgetting.soft).
        #
        # @return [Boolean] true if soft deleted successfully
        #
        def soft_delete!
          db.transaction do
            now = Time.now
            update(deleted_at: now)

            # Cascade soft delete to associated robot_nodes
            HTM::Models::RobotNode.where(node_id: id).update(deleted_at: now)

            # Cascade soft delete to associated node_tags
            HTM::Models::NodeTag.where(node_id: id).update(deleted_at: now)
          end
          true
        end

        # Restore a soft-deleted node, with its robot_nodes, node_tags and
        # the propositions soft-deleted along with it (same deleted_at). A
        # proposition whose content an active node holds now stays deleted.
        #
        # @return [Boolean] true if restored successfully
        # @raise [HTM::ValidationError] when an active node already holds the same content
        #
        def restore!
          restorable!
          db.transaction do
            HTM::NodeMerge.lock_shared
            ids = [id] + HTM::Forgetting.deleted_with(id)
            all = self.class.dataset.unfiltered
            all.where(id: ids).update(deleted_at: nil)
            HTM::Models::RobotNode.dataset.unfiltered.where(node_id: ids).update(deleted_at: nil)
            HTM::Models::NodeTag.dataset.unfiltered.where(node_id: ids).update(deleted_at: nil)
            self.deleted_at = nil
          end
          true
        end

        # Check if node is soft-deleted
        #
        # @return [Boolean] true if deleted_at is set
        #
        def deleted?
          !deleted_at.nil?
        end

        private

        # @raise [HTM::ValidationError] when an active node already holds this content
        def restorable!
          clash = self.class.where(content_hash:).exclude(ID => id).get(ID)
          raise HTM::ValidationError, "Node #{clash} already holds this content; it cannot be restored alongside it" if clash
        end
      end

      include Namespaced
      include VectorSimilarity
      include EmbeddingRecord
      include SoftDeletion

      # Associations
      one_to_many :robot_nodes, class: 'HTM::Models::RobotNode', key: :node_id
      many_to_many :robots, class: 'HTM::Models::Robot',
                   join_table: :robot_nodes, left_key: :node_id, right_key: :robot_id
      one_to_many :node_tags, class: 'HTM::Models::NodeTag', key: :node_id
      many_to_many :tags, class: 'HTM::Models::Tag',
                   join_table: :node_tags, left_key: :node_id, right_key: :tag_id

      one_to_many :node_entities, class: 'HTM::Models::NodeEntity', key: :node_id

      # Optional source file association (for nodes loaded from files)
      many_to_one :file_source, class: 'HTM::Models::FileSource', key: :source_id

      # Plugins
      plugin :validation_helpers
      plugin :timestamps, update_on_create: true

      # Override embedding getter to return a dense Array instead of String
      # pgvector returns sparsevec text "{1:0.1,2:0.2,...}/2000"; zeros are
      # restored up to embedding_dimension (or the last non-zero position)
      def embedding
        HTM::SqlBuilder.parse_embedding(super, length: embedding_dimension)
      end

      # Validations
      def validate
        super
        validates_presence %i[content content_hash]
        # content_hash is unique among active nodes only (the default dataset)
        validates_unique(:content_hash) { it.in_namespace(namespace) } if deleted_at.nil?
      end

      dataset_module Scopes
      keep_to_namespace
      # Apply default scope for active records
      set_dataset(dataset.where(Sequel[:nodes][:deleted_at] => nil))

      # Hooks
      def before_validation
        if content_hash.nil? && content
          self.content_hash = self.class.generate_content_hash(content)
        end
        super
      end

      def before_create
        now = Time.now
        self.created_at ||= now
        self.updated_at ||= now
        self.last_accessed ||= now
        super
      end

      def before_save
        self.updated_at = Time.now if changed_columns.any?
        super
      end

      # Class methods

      # Permanently delete all soft-deleted nodes of the current namespace
      # older than the specified time (see HTM::Forgetting.purge)
      #
      # @param older_than [Time] Delete nodes soft-deleted before this time
      # @return [Integer] Number of nodes permanently deleted
      #
      def self.purge_deleted(older_than:)
        HTM::Forgetting.purge(older_than)
      end

      # Soft delete file chunk nodes and the propositions extracted from
      # them, with their robot_nodes and node_tags, by the rule HTM#forget
      # follows (HTM::Forgetting): a proposition that another live node
      # yields, or that was remembered directly, stays. Everything gets the
      # same deleted_at, so Node#restore! on a chunk revives its propositions
      #
      # @param ids [Array<Integer>] Chunk node ids
      # @return [Integer] Number of chunks soft-deleted
      #
      def self.soft_delete_chunks(ids)
        HTM::Forgetting.soft(ids).named.size
      end

      # Stores +text+ as a proposition extracted from +source+: an extracted
      # node that takes the source's event time (unless the text states its
      # own), rests derived_from on the source and is linked to robot +robot_id+.
      # Embedding and tags are left to the caller.
      #
      # @param text [String] the proposition
      # @param source [Node] the node it was extracted from
      # @param robot_id [Integer] the robot it is linked to
      # @param speaker [String, nil] who said it, stored as metadata.speaker
      # @return [Node] the new proposition node
      #
      def self.create_proposition(text, source:, robot_id:, speaker: nil)
        node = create(content: text, token_count: HTM.count_tokens(text), epistemic_status: 'extracted', session_id: source.session_id,
                      **proposition_metadata(speaker), **HTM::EventTime.for_derived_text(text, source))
        node_id = node.id
        HTM::Models::NodeLink.link(from: node_id, to: source.id, kind: :derived_from, process: :proposition_job)
        HTM::Models::RobotNode.find_or_create(robot_id:, node_id:)
        node
      end

      # The metadata column of a new proposition
      #
      # @param speaker [String, nil] who said it
      # @return [Hash] metadata: with the speaker, or no columns without one
      #
      def self.proposition_metadata(speaker)
        speaker ? { metadata: { 'speaker' => speaker } } : {}
      end

      # Find a node by content hash, or return nil
      #
      # @param content [String] The content to search for
      # @return [Node, nil] The existing node or nil
      #
      def self.find_by_content(content)
        hash = generate_content_hash(content)
        first(content_hash: hash)
      end

      # Generate SHA-256 hash for content
      #
      # @param content [String] Content to hash
      # @return [String] 64-character hex hash
      #
      def self.generate_content_hash(content)
        Digest::SHA256.hexdigest(content.to_s)
      end

      # Instance methods

      # Get all tag names associated with this node
      #
      # @return [Array<String>] Array of hierarchical tag names
      #
      def tag_names
        tags_dataset.select_map(:name)
      end

      # Add tags to this node, creating the tags that don't exist. Only the
      # most specific names are linked, never their ancestors.
      #
      # @param tag_names [Array<String>, String] Tag name(s) to add
      # @return [void]
      #
      def add_tags(tag_names)
        HTM::Models::NodeTag.link_names(node_id: id, names: Array(tag_names))
      end

      # Remove a tag from this node
      #
      # @param tag_name [String] Tag name to remove
      # @return [void]
      #
      def remove_tag(tag_name)
        tag = HTM::Models::Tag.first(name: tag_name)
        return unless tag

        node_tags_dataset.where(tag_id: tag.id).delete
      end

      # The entities this node mentions, each resolved to the entity that
      # stands for it now (merged entities give their canonical entity)
      #
      # @return [Array<HTM::Models::Entity>] distinct, ordered by name
      #
      def entities
        HTM::Models::Entity.standing_with_ids(node_entities_dataset.select(:entity_id)).sort_by(&:name_order)
      end

      # Check if node is a proposition (an atomic fact extracted from another node)
      #
      # @return [Boolean] true for an extracted node that is not a file chunk
      #
      def proposition?
        epistemic_status == 'extracted' && source_id.nil?
      end

      # Check if the propositions job stored this node (it carries a
      # derived_from link made by that job). Unlike #proposition?, false for
      # a node merely remembered with status extracted.
      #
      # @return [Boolean]
      #
      def extracted_proposition?
        !HTM::Models::NodeLink.proposition_ids.where(from_node_id: id).empty?
      end

      # Counts one more statement of this memory (restated_count), without
      # touching updated_at. The increment is done in SQL, so concurrent
      # restatements are all counted.
      #
      # @return [Node] self, with the new count
      #
      def record_restatement!
        this.update(restated_count: Sequel[:restated_count] + 1)
        refresh
      end

      # Records that the memory was stated again: touches updated_at and
      # counts the restatement (see #record_restatement!)
      #
      # @return [Node] self, with the new count
      #
      def restate!
        update(updated_at: Time.now)
        record_restatement!
      end

      # Convert to hash (for compatibility with existing code)
      #
      # @return [Hash] Hash representation of the node
      #
      def to_hash
        values.transform_keys(&:to_s)
      end
      alias attributes to_hash

      in_own_namespace :soft_delete!, :restore!, :entities, :add_tags, :remove_tag, :nearest_neighbors
    end
  end
end
