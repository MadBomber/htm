# frozen_string_literal: true

require 'json'

class HTM
  module Robots
    # The changes the robot teams make to memory, as plain database operations.
    #
    # Robots reach these only through their tools (see Tools); keeping the
    # operations here, free of any LLM code, lets each one be tested against
    # the database on its own. Removals are soft deletes, so HTM's restore
    # and purge_deleted work on what the robots remove.
    module Actions
      module_function

      # Folds tag +from+ (and its descendants) into tag +into+
      #
      # from:a:b becomes into:a:b; every node tagged with a moved tag is
      # tagged with its new name (and that name's ancestors), and the old
      # tags and their links are soft-deleted.
      #
      # @param from [String] Tag name to retire
      # @param into [String] Tag name that replaces it
      # @return [Hash] :tags_retired and :links_moved counts
      # @raise [ArgumentError] when the merge is meaningless or circular
      #
      def merge_tags(from:, into:)
        validate_tag_merge!(from, into)

        HTM.db.transaction do
          moved = 0
          retired = tags_under(from).map do |old_tag|
            target = renamed_tag(old_tag.name, from, into)
            moved += relink_nodes(old_tag, target)
            old_tag.soft_delete!
            old_tag.name
          end
          { tags_retired: retired.size, links_moved: moved }
        end
      end

      # Merges duplicate nodes into one
      #
      # The kept node takes the dropped nodes' tags, robot links and access
      # counts; with +content+ it is rewritten and re-embedded and re-tagged.
      # Dropped nodes are soft-deleted with metadata merged_into.
      #
      # @param keep_id [Integer] Node that survives
      # @param drop_ids [Array<Integer>] Nodes folded into it
      # @param content [String, nil] Rewritten content for the kept node
      # @return [Hash] :kept and :dropped node ids
      #
      def merge_nodes(keep_id:, drop_ids:, content: nil)
        drop_ids = Array(drop_ids).map(&:to_i) - [keep_id.to_i]
        raise ArgumentError, 'merge_nodes needs at least one node to drop' if drop_ids.empty?

        HTM.db.transaction do
          keep  = active_node!(keep_id)
          drops = drop_ids.map { active_node!(it) }
          drops.each { absorb_node(keep, it) }
          rewrite_content(keep, content, ignore_ids: drop_ids) if content && content.strip != keep.content
          drops.each { retire_node(it, 'merged_into' => keep.id) }
          { kept: keep.id, dropped: drop_ids }
        end
      end

      # Retires a node whose facts a newer node contradicts
      #
      # @param stale_id [Integer] Node holding the outdated statement
      # @param current_id [Integer] Node holding the current statement
      # @param reason [String] Why the stale node is wrong now
      # @return [Hash] :superseded and :by node ids
      #
      def supersede_node(stale_id:, current_id:, reason:)
        raise ArgumentError, 'a node cannot supersede itself' if stale_id.to_i == current_id.to_i

        HTM.db.transaction do
          stale   = active_node!(stale_id)
          current = active_node!(current_id)
          merge_metadata(current.id, 'supersedes' => (Array(current.metadata&.[]('supersedes')) + [stale.id]).uniq)
          retire_node(stale, 'superseded_by' => current.id, 'superseded_reason' => reason.to_s)
          { superseded: stale.id, by: current.id }
        end
      end

      # Replaces cold nodes with one digest node that summarizes them
      #
      # @param htm [HTM] Instance the digest is remembered through (its robot owns the digest)
      # @param node_ids [Array<Integer>] Nodes to archive
      # @param summary [String] The digest's content
      # @return [Hash] :digest node id and :archived ids
      #
      def archive_nodes(htm:, node_ids:, summary:)
        nodes = Array(node_ids).map { active_node!(it) }
        raise ArgumentError, 'archive_nodes needs at least two nodes' if nodes.size < 2
        raise ArgumentError, 'summary must not be empty' if summary.to_s.strip.empty?

        tags      = nodes.map(&:tag_names).reduce(:&).to_a
        digest_id = htm.remember(summary, tags: tags, metadata: { 'digest_of' => nodes.map(&:id) })
        HTM.db.transaction { nodes.each { retire_node(it, 'archived_into' => digest_id) } }
        { digest: digest_id, archived: nodes.map(&:id) }
      end

      # Merges +values+ into a node's metadata without touching updated_at,
      # so bookkeeping never looks like a content change
      #
      # @param node_id [Integer]
      # @param values [Hash]
      # @return [Integer] rows updated
      #
      def merge_metadata(node_id, values)
        HTM.db[:nodes].where(id: node_id)
           .update(metadata: Sequel.lit("COALESCE(metadata, '{}'::jsonb) || ?::jsonb", JSON.generate(values)))
      end

      # The tag name +name+ gets when the +from+ subtree moves under +into+
      #
      # @return [String]
      #
      def renamed_name(name, from, into)
        return into if name == from

        "#{into}#{name.delete_prefix(from)}"
      end

      # -- helpers -------------------------------------------------------------

      def validate_tag_merge!(from, into)
        raise ArgumentError, 'cannot merge a tag into itself' if from == into
        raise ArgumentError, "cannot merge #{from} into its own descendant #{into}" if into.start_with?("#{from}:")
        raise ArgumentError, "invalid tag name: #{into}" unless into.match?(HTM::Models::Tag::TAG_FORMAT)
        raise ArgumentError, "unknown tag: #{from}" unless HTM::Models::Tag.first(name: from)
      end

      def tags_under(name)
        HTM::Models::Tag.where(Sequel.|({ name: name }, Sequel.like(:name, "#{name}:%"))).all
      end

      def renamed_tag(old_name, from, into)
        HTM::Models::Tag.find_or_create_with_ancestors(renamed_name(old_name, from, into))
      end

      # Links every node tagged +old_tag+ to the +targets+ chain; returns links moved
      def relink_nodes(old_tag, targets)
        links = HTM::Models::NodeTag.where(tag_id: old_tag.id).all
        links.each do |link|
          targets.each { HTM::Models::NodeTag.link(node_id: link.node_id, tag_id: it.id) }
          link.soft_delete!
        end
        links.size
      end

      def active_node!(id)
        HTM::Models::Node.first(id: id.to_i) || raise(ArgumentError, "no active node #{id}")
      end

      # Moves +drop+'s tags, robot links and access count onto +keep+
      def absorb_node(keep, drop)
        drop.tags.each { HTM::Models::NodeTag.link(node_id: keep.id, tag_id: it.id) }
        HTM::Models::RobotNode.where(node_id: drop.id).all.each { move_robot_link(it, keep) }
        HTM.db[:nodes].where(id: keep.id).update(access_count: Sequel[:access_count] + drop.access_count.to_i)
      end

      def move_robot_link(link, keep)
        existing = HTM::Models::RobotNode.first(robot_id: link.robot_id, node_id: keep.id)
        if existing
          existing.update(remember_count: existing.remember_count.to_i + link.remember_count.to_i)
          link.update(deleted_at: Time.now)
        else
          link.update(node_id: keep.id)
        end
      end

      # New content means a new hash, embedding and tag set
      def rewrite_content(keep, content, ignore_ids:)
        content_hash = HTM::Models::Node.generate_content_hash(content)
        clash = HTM::Models::Node.with_deleted.where(content_hash: content_hash).exclude(id: [keep.id, *ignore_ids]).first
        raise ArgumentError, "merged content already exists as node #{clash.id}" if clash

        keep.update(content: content, content_hash: content_hash)
        HTM::JobAdapter.enqueue(HTM::Jobs::GenerateEmbeddingJob, node_id: keep.id)
        HTM::JobAdapter.enqueue(HTM::Jobs::GenerateTagsJob, node_id: keep.id)
      end

      def retire_node(node, metadata)
        merge_metadata(node.id, metadata)
        node.soft_delete!
      end
    end
  end
end
