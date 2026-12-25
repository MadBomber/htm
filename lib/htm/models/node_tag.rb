# frozen_string_literal: true

require_relative 'namespaced'
require_relative 'soft_deletion'

class HTM
  module Models
    # NodeTag model - join table for many-to-many relationship between nodes and tags
    class NodeTag < Sequel::Model(:node_tags)
      extend Namespaced::ClassMethods
      include SoftDeletion

      # Associations
      many_to_one :node, class: 'HTM::Models::Node', key: :node_id
      many_to_one :tag, class: 'HTM::Models::Tag', key: :tag_id

      # Plugins
      plugin :validation_helpers
      plugin :timestamps, update_on_create: true

      # Validations
      def validate
        super
        validates_presence %i[node_id tag_id]
        validates_unique %i[node_id tag_id], message: "already associated with this node"
      end

      # Dataset methods (scopes)
      dataset_module do
        def active
          where(deleted_at: nil)
        end

        def for_node(node_id)
          where(node_id: node_id)
        end

        def for_tag(tag_id)
          where(tag_id: tag_id)
        end

        def recent
          order(Sequel.desc(:created_at))
        end

        def deleted
          # unfiltered drops the default deleted_at IS NULL scope
          unfiltered.exclude(deleted_at: nil)
        end

        def with_deleted
          unfiltered
        end
      end

      # A row is in the namespace of its node
      keep_to_namespace_of :nodes, :node_id

      # Apply default scope for active records
      set_dataset(dataset.where(Sequel[:node_tags][:deleted_at] => nil))

      # Link a node to a tag, restoring a soft-deleted link if one exists
      #
      # The unique index on (node_id, tag_id) covers soft-deleted rows, which
      # the default scope hides, so find_or_create would try to INSERT a duplicate.
      #
      # @param node_id [Integer] Node database ID
      # @param tag_id [Integer] Tag database ID
      # @return [NodeTag] the active link
      #
      def self.link(node_id:, tag_id:)
        ids = { node_id:, tag_id: }
        node_tag = with_deleted.first(ids) ||
                   HTM::CreationLock.hold(:node_tag, node_id, tag_id) { linked(ids) }
        node_tag.restore! if node_tag.deleted?
        node_tag
      end

      # @param ids [Hash] node_id: and tag_id:
      # @return [NodeTag] the row with these ids, soft-deleted or not, or a new one
      #
      def self.linked(ids) = with_deleted.first(ids) || create(ids)

      # Link a node to the most specific of +names+, creating the tags that
      # do not exist yet
      #
      # Ancestors are not linked: "database:postgresql" already says the node
      # is under "database" (see Tag.most_specific).
      #
      # @param node_id [Integer] Node database ID
      # @param names [Array<String>] Hierarchical tag names
      # @return [Array<NodeTag>] the active links
      #
      def self.link_names(node_id:, names:)
        tags = HTM::Models::Tag
        tags.most_specific(names).map { link(node_id:, tag_id: tags.find_or_create_by_name(it).id) }
      end

      # Hooks
      def before_create
        self.created_at ||= Time.now
        super
      end
    end
  end
end
