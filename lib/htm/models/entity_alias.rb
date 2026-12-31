# frozen_string_literal: true

require_relative 'namespaced'

class HTM
  module Models
    # EntityAlias: another spelling of an entity ("Dr. Chen" for "Alice
    # Chen"). An alias belongs to the entity it was learned for and never
    # moves: when that entity is merged, its aliases resolve to the entity
    # standing for it (see Entity.lookup).
    class EntityAlias < Sequel::Model(:entity_aliases)
      extend Namespaced::ClassMethods

      many_to_one :entity, class: 'HTM::Models::Entity', key: :entity_id

      plugin :validation_helpers

      # A row is in the namespace of its entity
      keep_to_namespace_of :entities, :entity_id

      def validate
        super
        validates_presence %i[entity_id alias]
      end

      # Record +text+ as an alias of an entity, or return the alias already
      # there (aliases are unique per entity, whatever the case)
      #
      # @param entity_id [Integer]
      # @param text [String] the alias, already normalized (Entity.normalize_name)
      # @return [EntityAlias]
      def self.record(entity_id:, text:)
        dataset.insert_conflict.insert(entity_id:, alias: text)
        spelled(text).first(entity_id:)
      end

      # Aliases spelled +name+, whatever the case. PostgreSQL lower-cases
      # both sides, as the unique index does (Ruby's downcase differs from
      # it for some letters).
      #
      # @param name [String]
      # @return [Sequel::Dataset]
      def self.spelled(name)
        where(Sequel.function(:lower, :alias) => Sequel.function(:lower, HTM::EntityText.normalize_name(name)))
      end
    end
  end
end
