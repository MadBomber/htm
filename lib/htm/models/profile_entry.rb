# frozen_string_literal: true

require_relative 'soft_deletion'
require_relative 'namespaced'

class HTM
  module Models
    # ProfileEntry: one durable statement about one entity (see HTM::Profile,
    # which owns the rules: kinds, limits, sources).
    #
    # entity_id is the entity the entry was written for. A merge never
    # rewrites it; readers cover the entity's whole family instead
    # (.for_entities), which is what keeps merges reversible.
    #
    # source_node_ids are the nodes the entry came from. A soft-deleted node
    # stays in the list; a permanently deleted one is taken out by the
    # profile_entries_node_purged trigger, which also deletes an entry left
    # with no source.
    #
    # Removal is a soft delete: the default dataset holds the entries that
    # are part of a profile.
    class ProfileEntry < Sequel::Model(:profile_entries)
      extend Namespaced::ClassMethods
      include SoftDeletion

      # profile_entries.id, qualified so it stays unambiguous in joins
      ID = Sequel[:profile_entries][:id]

      many_to_one :entity, class: 'HTM::Models::Entity', key: :entity_id
      many_to_one :robot, class: 'HTM::Models::Robot', key: :robot_id

      plugin :validation_helpers
      plugin :timestamps, update_on_create: true

      def validate
        super
        validates_presence %i[entity_id kind content]
        validates_includes HTM::Profile::KINDS, :kind
      end

      dataset_module do
        # Entries of the given entities and of everything merged into them
        #
        # @param entities [Entity, Integer, Array<Entity, Integer>]
        def for_entities(entities)
          where(entity_id: HTM::Models::Entity.family_ids_for(HTM::Models::Entity.ids_of(entities)))
        end

        # Entries that cite node +node_id+ as a source
        def citing(node_id) = where(Sequel.lit('source_node_ids @> ARRAY[?]::bigint[]', node_id.to_i))

        # Oldest first
        def oldest_first = order(:created_at, ID)

        def deleted = unfiltered.exclude(Sequel[:profile_entries][:deleted_at] => nil)

        def with_deleted = unfiltered
      end

      # Default scope: entries that are not soft-deleted
      # An entry is in the namespace of its entity
      keep_to_namespace do |scope|
        namespace = scope.condition(:namespace)
        namespace == true || { Sequel[:profile_entries][:entity_id] => db[:entities].where(namespace).select(:id) }
      end
      set_dataset(dataset.where(Sequel[:profile_entries][:deleted_at] => nil))

      # @param ids [Array<Integer>] node ids
      # @return [Sequel::Postgres::PGArray] the value source_node_ids takes: distinct, sorted
      def self.source_array(ids) = Sequel.pg_array(Array(ids).map(&:to_i).uniq.sort, :bigint)

      # @return [Array<Integer>] ids of the nodes the entry came from
      def source_ids = source_node_ids.to_a.map(&:to_i)
    end
  end
end
