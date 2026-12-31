# frozen_string_literal: true

require_relative 'namespaced'

class HTM
  module Models
    # EntityIdentifier: what an entity is called in a published authority
    # ("HGNC:4984" in hgnc). An entity can have several. Like an alias, an
    # identifier belongs to the row it was given to and never moves: when that
    # entity is merged, it leads to the entity standing for it.
    class EntityIdentifier < Sequel::Model(:entity_identifiers)
      extend Namespaced::ClassMethods

      many_to_one :entity, class: 'HTM::Models::Entity', key: :entity_id

      plugin :validation_helpers

      # A row is in the namespace of its entity
      keep_to_namespace_of :entities, :entity_id

      # Identifiers of the entities bound to it and of everything merged into them
      FAMILY_SQL = <<~SQL
        WITH RECURSIVE family(id, root_id) AS (
          SELECT id, id FROM entities WHERE id IN ?
          UNION
          SELECT e.id, f.root_id FROM entities e JOIN family f ON e.merged_into_id = f.id
        )
        SELECT DISTINCT f.root_id, i.authority, i.external_id
        FROM family f JOIN entity_identifiers i ON i.entity_id = f.id
        ORDER BY f.root_id, i.authority, i.external_id
      SQL

      def validate
        super
        validates_presence %i[entity_id authority external_id]
      end

      # Give an entity an identifier it does not have yet
      #
      # @param entity_id [Integer]
      # @param authority [String]
      # @param external_id [String]
      # @return [void]
      def self.record(entity_id:, authority:, external_id:)
        dataset.insert_conflict.insert(entity_id:, authority:, external_id:)
      end

      # @param entity_ids [Array<Integer>]
      # @return [Hash{Integer => Hash{String => Array<String>}}] entity id => authority => identifiers,
      #   with those of the entities merged into it
      def self.by_entity(entity_ids)
        db.fetch(FAMILY_SQL, entity_ids).each_with_object({}) do |row, found|
          entity_id, authority, external_id = row.values_at(:root_id, :authority, :external_id)
          ((found[entity_id] ||= {})[authority] ||= []) << external_id
        end
      end

      # Whether an authority says two entities are different things: it has an
      # identifier for each, and none for both
      #
      # @param ids [Array<Integer>] two entity ids
      # @return [Boolean]
      def self.conflict?(ids)
        known = by_entity(ids)
        first, second = ids.map { known.fetch(it, {}) }
        (first.keys & second.keys).any? { |authority| !first[authority].intersect?(second[authority]) }
      end
    end
  end
end
