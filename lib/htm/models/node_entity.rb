# frozen_string_literal: true

require_relative 'namespaced'

class HTM
  module Models
    # NodeEntity: a mention, one node naming one entity as one surface text.
    #
    # entity_id is the entity as resolved when the mention was written. A
    # merge never rewrites it; readers cover an entity's whole family instead
    # (Entity#family_ids), which is what keeps merges reversible.
    class NodeEntity < Sequel::Model(:node_entities)
      extend Namespaced::ClassMethods

      # What .link may record besides the mention's unique key
      DETAILS = %i[role start_offset end_offset confidence].freeze

      many_to_one :node, class: 'HTM::Models::Node', key: :node_id
      many_to_one :entity, class: 'HTM::Models::Entity', key: :entity_id

      plugin :validation_helpers

      def validate
        super
        validates_presence %i[node_id entity_id surface_text]
      end

      dataset_module do
        def for_node(node_id) = where(node_id:)

        # Mentions of the given entities and of everything merged into them
        #
        # @param entities [Entity, Integer, Array<Entity, Integer>]
        def for_entities(entities)
          where(entity_id: HTM::Models::Entity.family_ids_for(HTM::Models::Entity.ids_of(entities)))
        end

        # Mentions whose node is not soft-deleted
        def on_active_nodes
          where(node_id: HTM::Models::Node.select(HTM::Models::Node::ID))
        end
      end

      # A row is in the namespace of its node
      keep_to_namespace_of :nodes, :node_id

      # Record that a node mentions an entity as +surface_text+, or return
      # the mention already there. Idempotent on (node_id, entity_id,
      # surface_text): a repeat leaves the stored details as they were.
      #
      # @param node_id [Integer]
      # @param entity_id [Integer]
      # @param surface_text [String] the entity as written in the node
      # @param details [Hash] role:, start_offset:, end_offset:, confidence: (see DETAILS)
      # @return [NodeEntity]
      # @raise [ArgumentError] for an unknown detail
      def self.link(node_id:, entity_id:, surface_text:, **details)
        unknown = details.keys - DETAILS
        raise ArgumentError, "unknown mention details: #{unknown.join(', ')}" unless unknown.empty?

        key = { node_id:, entity_id:, surface_text: }
        dataset.insert_conflict.insert(**key, **details.compact)
        first(key)
      end

      # Copy onto +node+ the mentions of other nodes that its content names
      # (the surface text occurs in it), located in that content. A mention
      # the node already has is left as it is.
      #
      # @param node [HTM::Models::Node] the node taking the mentions
      # @param from_ids [Array<Integer>] ids of the nodes whose mentions to copy
      # @return [Array<NodeEntity>] the node's mentions that were copied or already there
      def self.carry(node, from_ids)
        node_id = node.id
        content = node.content
        where(node_id: from_ids).order(:id).all.filter_map do |mention|
          surface_text = mention.surface_text
          offsets = HTM::EntityText.locate(content, surface_text)
          next unless offsets[:start_offset]

          link(node_id:, entity_id: mention.entity_id, surface_text:, role: mention.role, confidence: mention.confidence, **offsets)
        end
      end

      # Bring a node's mentions in line with its content after the content
      # changed: a mention whose surface text is still there is located
      # again, the others are deleted
      #
      # @param node [HTM::Models::Node]
      # @return [Integer] mentions the node keeps
      def self.refit(node)
        content = node.content
        for_node(node.id).all.count do |mention|
          offsets = HTM::EntityText.locate(content, mention.surface_text)
          offsets[:start_offset] ? mention.update(offsets) : !mention.delete
        end
      end
    end
  end
end
