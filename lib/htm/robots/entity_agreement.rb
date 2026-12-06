# frozen_string_literal: true

class HTM
  module Robots
    # What the entities two memories mention say about the pair, for the
    # consolidator and the contradiction detector.
    #
    # Entities are compared as the canonical entities standing for them, so
    # a merged entity and the one it was merged into count as the same.
    # Nothing here applies unless both memories mention entities: a memory
    # without mentions is judged as it was before entities existed.
    #
    # The judgments are made by Pair, on plain lists of entities (anything
    # with #id and #entity_type) and without a database;
    # .entities_by_node fetches the lists.
    #
    # @example
    #   found = HTM::Robots::EntityAgreement.entities_by_node([12, 15])
    #   HTM::Robots::EntityAgreement::Pair.new(first: found[12], second: found[15]).disagree?
    #
    module EntityAgreement
      # The entities of two memories
      Pair = Data.define(:first, :second) do
        # Whether both memories name entities, so the pair can be judged by them
        def comparable? = first.any? && second.any?

        # Whether the memories have an entity in common
        def share? = first.map(&:id).intersect?(second.map(&:id))

        # Whether the memories are about different things of one kind: each
        # names an entity the other does not, and those are of the same type
        # (one memory about Alice, the other about Bob). A memory that only
        # adds entities to the other's does not disagree with it.
        def disagree? = EntityAgreement.types_only_in(first, second).intersect?(EntityAgreement.types_only_in(second, first))

        # Whether both memories name entities and none in common
        def unrelated? = comparable? && !share?
      end

      module_function

      # The canonical entities each node mentions
      #
      # @param node_ids [Array<Integer>]
      # @return [Hash{Integer => Array<HTM::Models::Entity>}] every given id is a key
      def entities_by_node(node_ids)
        ids       = Array(node_ids).compact.map(&:to_i).uniq
        mentioned = mentioned_ids(ids)
        canonical = canonical_entities(mentioned.values.flatten.uniq)
        ids.to_h { [it, canonical.values_at(*mentioned.fetch(it, [])).compact.uniq(&:id)] }
      end

      # The entities each node's mentions point at, as stored (merged ones included)
      #
      # @param node_ids [Array<Integer>]
      # @return [Hash{Integer => Array<Integer>}] node id => entity ids; nodes without mentions are left out
      def mentioned_ids(node_ids)
        HTM::Models::NodeEntity.where(node_id: node_ids).distinct.select_hash_groups(:node_id, :entity_id)
      end

      # The entity standing for each of the given ones
      #
      # @param entity_ids [Array<Integer>]
      # @return [Hash{Integer => HTM::Models::Entity}] soft-deleted entities are left out
      def canonical_entities(entity_ids)
        HTM::Models::Entity.with_ids(entity_ids).all.to_h { [it.id, it.canonical] }.reject { |_id, entity| entity.deleted? }
      end

      # Types of the entities in +entities+ that +others+ does not have
      #
      # @return [Array<String>]
      def types_only_in(entities, others)
        other_ids = others.map(&:id)
        entities.reject { other_ids.include?(it.id) }.map(&:entity_type).uniq
      end

      # Whether two nodes disagree by their entities (see Pair#disagree?)
      #
      # @param node_id [Integer]
      # @param other_id [Integer]
      # @return [Boolean]
      def nodes_disagree?(node_id, other_id)
        found = entities_by_node([node_id, other_id])
        Pair.new(first: found.fetch(node_id.to_i, []), second: found.fetch(other_id.to_i, [])).disagree?
      end

      # The ids in +other_ids+ whose nodes may be about the same thing as
      # +node_id+: all but those Pair#unrelated? to it
      #
      # @param node_id [Integer]
      # @param other_ids [Array<Integer>]
      # @param entities [Hash{Integer => Array}] from .entities_by_node; a node it lacks has no entities
      # @return [Array<Integer>]
      def related_ids(node_id, other_ids, entities)
        first = entities.fetch(node_id, [])
        other_ids.reject { Pair.new(first:, second: entities.fetch(it, [])).unrelated? }
      end
    end
  end
end
