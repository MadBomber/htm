# frozen_string_literal: true

require_relative '../tag_tree'

class HTM
  module Models
    # Tag model - represents unique tag names
    # Tags have a many-to-many relationship with nodes through node_tags
    class Tag < Sequel::Model(:tags)
      # Associations
      one_to_many :node_tags, class: 'HTM::Models::NodeTag', key: :tag_id
      many_to_many :nodes, class: 'HTM::Models::Node',
                   join_table: :node_tags, left_key: :tag_id, right_key: :node_id

      # Plugins
      plugin :validation_helpers
      plugin :timestamps, update_on_create: true

      # Tag name format regex
      TAG_FORMAT = /\A[a-z0-9-]+(:[a-z0-9-]+)*\z/

      # Dataset methods (scopes), also available as Tag class methods
      module Scopes
        # Soft delete - by default, only show non-deleted tags
        def active
          where(deleted_at: nil)
        end

        def by_name(name)
          where(name: name)
        end

        def with_prefix(prefix)
          where(Sequel.like(:name, "#{HTM::SqlBuilder.sanitize_like_pattern(prefix)}%"))
        end

        def hierarchical
          where(Sequel.like(:name, '%:%'))
        end

        def root_level
          exclude(Sequel.like(:name, '%:%'))
        end

        def deleted
          # unfiltered drops the default deleted_at IS NULL scope
          unfiltered.exclude(deleted_at: nil)
        end

        def with_deleted
          unfiltered
        end

        # Orphaned tags - tags with no active (non-deleted) node associations
        def orphaned
          where(
            Sequel.lit(
              "NOT EXISTS (
                SELECT 1 FROM node_tags
                JOIN nodes ON nodes.id = node_tags.node_id
                WHERE node_tags.tag_id = tags.id
                AND node_tags.deleted_at IS NULL
                AND nodes.deleted_at IS NULL
              )"
            )
          )
        end
      end

      # Validations
      def validate
        super
        validates_presence :name
        validates_format TAG_FORMAT, :name,
                         message: "must be lowercase with hyphens, using colons for hierarchy (e.g., 'database:postgresql:performance')"
        validates_unique :name, message: "already exists"
      end

      dataset_module Scopes

      # Apply default scope for active records
      set_dataset(dataset.where(Sequel[:tags][:deleted_at] => nil))

      # Hooks
      def before_create
        self.created_at ||= Time.now
        super
      end

      # Class methods

      # Check if a tag exists with the given conditions
      #
      # @param conditions [Hash] Conditions to check
      # @return [Boolean] true if a matching tag exists
      #
      def self.exists?(conditions = {})
        where(conditions).any?
      end

      # Find tags with a given prefix (hierarchical query)
      #
      # @param prefix [String] Tag prefix to match (e.g., "database" matches "database:postgresql")
      # @return [Sequel::Dataset] Tags matching the prefix
      #
      def self.find_by_topic_prefix(prefix)
        dataset.with_prefix(prefix)
      end

      # Get the most frequently used tags
      #
      # @param limit [Integer] Maximum number of tags to return (default: 10)
      # @return [Array<Tag>] Tags with usage_count attribute
      #
      def self.popular_tags(limit = 10)
        dataset
          .select_append { count(node_tags[:id]).as(usage_count) }
          .join(:node_tags, tag_id: :id)
          .group(:id)
          .order(Sequel.desc(:usage_count))
          .limit(limit)
          .all
      end

      # Find or create a tag by name
      #
      # A soft-deleted tag with this name is restored rather than inserted
      # again, since the unique index on name still covers deleted rows.
      #
      # @param name [String] Hierarchical tag name (e.g., "database:postgresql")
      # @return [Tag] The found, restored or created tag
      #
      def self.find_or_create_by_name(name)
        tag = first(name: name)
        return tag if tag

        deleted_tag = with_deleted.first(name: name)
        if deleted_tag
          deleted_tag.restore!
          return deleted_tag
        end

        create(name: name)
      end

      # Expand a hierarchical tag name into all ancestor paths
      #
      # @param tag_name [String] Hierarchical tag (e.g., "a:b:c:d")
      # @return [Array<String>] All paths from root to leaf
      #
      def self.expand_hierarchy(tag_name)
        return [] if tag_name.nil? || tag_name.empty?

        levels = tag_name.split(':')
        (1..levels.size).map { |i| levels[0, i].join(':') }
      end

      # Find or create a tag and all its ancestor tags
      #
      # @param name [String] Hierarchical tag name (e.g., "database:postgresql:extensions")
      # @return [Array<Tag>] All created/found tags from root to leaf
      #
      def self.find_or_create_with_ancestors(name)
        expand_hierarchy(name).map do |tag_name|
          find_or_create_by_name(tag_name)
        end
      end

      # Returns a nested hash tree structure of the tags in +dataset+
      #
      # @param dataset [Sequel::Dataset] Tags to include (default: every active tag)
      # @return [Hash] Nested hash representing the tag hierarchy
      #
      def self.tree(dataset = self.dataset)
        tag_tree(dataset).to_h
      end

      # Returns a formatted string representation of the tag tree
      #
      # @param dataset [Sequel::Dataset] Tags to include (default: every active tag)
      # @return [String] Formatted tree string
      #
      def self.tree_string(dataset = self.dataset)
        tag_tree(dataset).to_text
      end

      # Returns a Mermaid flowchart representation of the tag tree
      #
      # @param direction [String] Flow direction: 'TD' (top-down), 'LR' (left-right), 'BT', 'RL'
      # @param dataset [Sequel::Dataset] Tags to include (default: every active tag)
      # @return [String] Mermaid flowchart syntax
      #
      def self.tree_mermaid(direction: 'TD', dataset: self.dataset)
        tag_tree(dataset).to_mermaid(direction)
      end

      # Returns an SVG representation of the tag tree
      #
      # @param title [String] Optional title for the SVG
      # @param dataset [Sequel::Dataset] Tags to include (default: every active tag)
      # @return [String] SVG markup
      #
      def self.tree_svg(title: 'HTM Tag Hierarchy', dataset: self.dataset)
        tag_tree(dataset).to_svg(title)
      end

      # @param dataset [Sequel::Dataset] Tags to include
      # @return [HTM::TagTree] Hierarchy of the tag names in dataset
      def self.tag_tree(dataset)
        HTM::TagTree.from_names(dataset.order(:name).select_map(:name))
      end

      # Instance methods

      # Get the root (top-level) topic of this tag
      #
      # @return [String] The first segment of the hierarchical tag
      #
      def root_topic
        name.split(':').first
      end

      # Get all hierarchy levels of this tag
      #
      # @return [Array<String>] Array of topic segments
      #
      def topic_levels
        name.split(':')
      end

      # Get the depth (number of levels) of this tag
      #
      # @return [Integer] Number of hierarchy levels
      #
      def depth
        topic_levels.length
      end

      # Check if this tag is hierarchical (has child levels)
      #
      # @return [Boolean] True if tag contains colons (hierarchy separators)
      #
      def hierarchical?
        name.include?(':')
      end

      # Get the number of nodes using this tag
      #
      # @return [Integer] Count of nodes with this tag
      #
      def usage_count
        node_tags_dataset.count
      end

      # Soft delete - mark tag as deleted without removing from database
      #
      # @return [Boolean] true if soft deleted successfully
      #
      def soft_delete!
        update(deleted_at: Time.now)
        true
      end

      # Restore a soft-deleted tag
      #
      # @return [Boolean] true if restored successfully
      #
      def restore!
        # Use unfiltered dataset to bypass the default scope that excludes deleted records
        self.class.dataset.unfiltered.where(id: id).update(deleted_at: nil)
        self.deleted_at = nil
        true
      end

      # Check if tag is soft-deleted
      #
      # @return [Boolean] true if deleted_at is set
      #
      def deleted?
        !deleted_at.nil?
      end
    end
  end
end
