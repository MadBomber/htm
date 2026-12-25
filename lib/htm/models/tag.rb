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
          where(HTM::Models::Tag.prefix_condition(prefix))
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

      # Condition: a tag's name starts with +prefix+, or, with a tag
      # vocabulary, another position of its term does
      #
      # @param prefix [String]
      # @return [Sequel::SQL::Expression] on the tags table
      #
      def self.prefix_condition(prefix)
        pattern = "#{HTM::SqlBuilder.sanitize_like_pattern(prefix)}%"
        named   = Sequel.like(Sequel[:tags][:name], pattern)
        HTM::TagVocabulary.enabled? ? named | Sequel.lit(HTM::TagVocabulary.elsewhere_sql('tags', 'extra.path LIKE ?'), pattern) : named
      end

      # How the tags in use group the memories. A tag on one memory groups nothing.
      #
      # @return [Hash] tags: in use, used_once: on exactly one active node, used_once_share: (0.0-1.0),
      #   from_vocabulary: made from a vocabulary term
      #
      def self.usage
        row = db[<<~SQL].first
          SELECT count(*) AS tags, count(*) FILTER (WHERE used = 1) AS used_once, count(vocabulary_term_id) AS from_vocabulary
          FROM (SELECT tags.id, tags.vocabulary_term_id, count(*) AS used
                FROM tags JOIN node_tags ON node_tags.tag_id = tags.id JOIN nodes ON nodes.id = node_tags.node_id
                WHERE tags.deleted_at IS NULL AND node_tags.deleted_at IS NULL AND nodes.deleted_at IS NULL
                GROUP BY tags.id) counted
        SQL
        { **row, used_once_share: row[:used_once].fdiv([row[:tags], 1].max).round(3) }
      end

      # Get the most frequently used tags
      #
      # @param limit [Integer] Maximum number of tags to return (default: 10)
      # @return [Array<Tag>] Tags with usage_count attribute
      #
      def self.popular_tags(limit = 10)
        dataset
          .select_all(:tags)
          .select_append { count(node_tags[:id]).as(usage_count) }
          .join(:node_tags, tag_id: :id)
          .group(Sequel[:tags][:id])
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

      # The names that have no descendant in the list
      #
      # A tag implies its ancestors ("database:postgresql" is under "database"),
      # so a node is linked only to the most specific tags it was given.
      #
      # @param names [Array<String>] Hierarchical tag names
      # @return [Array<String>] the names, without duplicates and without any
      #   name another one is under, in the order given
      #
      def self.most_specific(names)
        names = names.uniq
        names.reject { |name| names.any? { it.start_with?("#{name}:") } }
      end

      # SQL condition: the tag name +name_sql+ is the tag +wanted_sql+ or one
      # under it ("database:postgresql" is under "database")
      #
      # Nodes are linked only to their most specific tags, so anything that
      # asks "is this node under tag X" compares names this way.
      #
      # @param name_sql [String] SQL expression of a stored tag name
      # @param wanted_sql [String] SQL expression of the tag asked for
      # @return [String]
      #
      def self.under_sql(name_sql, wanted_sql)
        "(#{name_sql} = #{wanted_sql} OR starts_with(#{name_sql}, #{wanted_sql} || ':'))"
      end

      # SQL selecting every path of a node's live tags: each tag and each of
      # its ancestors, once ("a:b" and "a:c" give "a", "a:b", "a:c")
      #
      # @param node_id_sql [String] SQL expression of the node id
      # @return [String] a SELECT of one text column, path
      #
      def self.paths_sql(node_id_sql)
        <<~SQL.chomp
          SELECT DISTINCT array_to_string(levels[1:depth], ':') AS path
          FROM node_tags path_links
          JOIN tags path_tags ON path_tags.id = path_links.tag_id AND path_tags.deleted_at IS NULL
          CROSS JOIN LATERAL string_to_array(path_tags.name, ':') AS levels
          CROSS JOIN LATERAL generate_series(1, cardinality(levels)) AS depth
          WHERE path_links.node_id = #{node_id_sql} AND path_links.deleted_at IS NULL
        SQL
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
