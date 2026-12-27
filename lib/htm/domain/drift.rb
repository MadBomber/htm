# frozen_string_literal: true

class HTM
  module Domain
    # What a namespace holds that does not fit its domain, because it was
    # stored under another one. Nothing of it is changed.
    #
    # tags     - Integer active memories tagged under other profiles
    # entities - Integer active memories whose entities were extracted under other profiles
    # types    - Hash of the entity types in use that the domain does not have => number of entities
    Drift = Data.define(:tags, :entities, :types) do
      # @param namespace [String]
      # @return [Drift]
      def self.of(namespace)
        HTM::Namespace.with(namespace) do
          new(tags: memories(:tags), entities: memories(:entities), types: foreign_types(HTM.config.entity_types))
        end
      end

      # @param kind [Symbol] of the HTM::EnrichmentStamp
      # @return [Integer] active memories of the current namespace
      def self.memories(kind)
        rows(:nodes).where(HTM::EnrichmentStamp.under_other_domain(kind)).count
      end

      # @param known [Array<String>] entity types
      # @return [Hash{String => Integer}] the other types in the current namespace
      def self.foreign_types(known)
        rows(:entities).where(merged_into_id: nil).exclude(entity_type: known)
                       .group_and_count(:entity_type).order(:entity_type).as_hash(:entity_type, :count)
      end

      # @param table [Symbol]
      # @return [Sequel::Dataset] what is not forgotten in the current namespace
      def self.rows(table) = HTM.db[table].where(deleted_at: nil).where(HTM::Namespace.condition(table))

      # @return [Boolean]
      def any? = tags.positive? || entities.positive? || types.any?
    end
  end
end
