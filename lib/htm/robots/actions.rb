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
      # A move of tag +from+, and the subtree under it, to the name +into+
      TagMove = Data.define(:from, :into) do
        # The tag name +name+ gets when the +from+ subtree moves under +into+
        #
        # @return [String]
        def rename(name) = name == from ? into : "#{into}#{name.delete_prefix(from)}"

        # @raise [ArgumentError] when the move is meaningless or circular
        def validate!
          raise ArgumentError, 'cannot merge a tag into itself' if from == into
          raise ArgumentError, "cannot merge #{from} into its own descendant #{into}" if into.start_with?("#{from}:")
          raise ArgumentError, "invalid tag name: #{into}" unless into.match?(HTM::Models::Tag::TAG_FORMAT)
          raise ArgumentError, "unknown tag: #{from}" unless HTM::Models::Tag.first(name: from)
        end

        # Tag +from+ and its descendants
        def subtree_tags
          HTM::Models::Tag.where(Sequel.|({ name: from }, Sequel.like(:name, "#{from}:%"))).all
        end

        # The tag chain (with ancestors) +old_name+ moves to
        def target_for(old_name) = HTM::Models::Tag.find_or_create_with_ancestors(rename(old_name))
      end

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
        move = TagMove.new(from:, into:)
        move.validate!

        HTM.db.transaction do
          tags = move.subtree_tags
          { tags_retired: tags.size, links_moved: tags.sum { retire_tag(it, move) } }
        end
      end

      # Merges duplicate nodes into one
      #
      # The kept node takes the dropped nodes' tags, robot links and access
      # counts, and its event span widens to cover theirs; with +content+ it
      # is rewritten and re-embedded and re-tagged.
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
          keep = active_node!(keep_id)
          drops = drop_ids.map { active_node!(it) }
          drops.each { fold_node(keep, it) }
          widen_span(keep, drops)
          rewrite_content(keep, content, ignore_ids: drop_ids) if content && content.strip != keep.content
          { kept: keep.id, dropped: drop_ids }
        end
      end

      # Retires a node whose facts a newer node contradicts
      #
      # The stale node's state stops being valid when the current one starts
      # (its valid_until is set), so recall(as_of:) before that moment still
      # finds it once restored, and the history keeps the boundary.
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
          by_id   = current.id
          old_id  = stale.id
          merge_metadata(by_id, 'supersedes' => (Array(current.metadata&.[]('supersedes')) + [old_id]).uniq)
          close_validity(stale, current)
          retire_node(stale, 'superseded_by' => by_id, 'superseded_reason' => reason.to_s)
          { superseded: old_id, by: by_id }
        end
      end

      # Replaces cold nodes with one digest node that summarizes them
      #
      # The digest's event span runs from the earliest archived event to the
      # latest, so a timeframe search still finds what it summarizes.
      #
      # @param htm [HTM] Instance the digest is remembered through (its robot owns the digest)
      # @param node_ids [Array<Integer>] Nodes to archive
      # @param summary [String] The digest's content
      # @return [Hash] :digest node id and :archived ids
      #
      def archive_nodes(htm:, node_ids:, summary:)
        nodes = Array(node_ids).map { active_node!(it) }
        validate_archive!(nodes, summary)

        ids       = nodes.map(&:id)
        span      = HTM::EventTime.derived_from(nodes)
        digest_id = htm.remember(summary, tags: shared_tags(nodes), metadata: { 'digest_of' => ids },
                                          **span.slice(:occurred_at, :occurred_until))
        HTM.db[:nodes].where(id: digest_id).update(time_source: 'derived')
        HTM.db.transaction { nodes.each { retire_node(it, 'archived_into' => digest_id) } }
        { digest: digest_id, archived: ids }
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

      # -- helpers -------------------------------------------------------------

      # Stretches +keep+'s event span over +drops+' (earliest start, latest
      # end), without touching updated_at
      def widen_span(keep, drops)
        span = HTM::EventTime.derived_from([keep, *drops])
        return if span[:occurred_at] == keep.occurred_at && span[:occurred_until] == keep.occurred_until

        HTM.db[:nodes].where(id: keep.id).update(span.slice(:occurred_at, :occurred_until, :time_source))
      end

      # Ends +stale+'s validity where +current+'s begins, when that is after
      # +stale+ began and +stale+ has no end yet
      def close_validity(stale, current)
        boundary = current.valid_from || current.occurred_at
        start    = stale.valid_from || stale.occurred_at
        return if stale.valid_until || boundary.nil? || (start && boundary < start)

        HTM.db[:nodes].where(id: stale.id).update(valid_until: boundary)
      end

      # @raise [ArgumentError] unless there are two nodes and a summary
      def validate_archive!(nodes, summary)
        raise ArgumentError, 'archive_nodes needs at least two nodes' if nodes.size < 2
        raise ArgumentError, 'summary must not be empty' if summary.to_s.strip.empty?
      end

      # Tag names every node carries
      def shared_tags(nodes) = nodes.map(&:tag_names).reduce(:&).to_a

      # Relinks +old_tag+'s nodes to its new name and soft-deletes it;
      # returns links moved
      def retire_tag(old_tag, move)
        moved = relink_nodes(old_tag, move.target_for(old_tag.name))
        old_tag.soft_delete!
        moved
      end

      # Links every node tagged +old_tag+ to the +targets+ chain; returns links moved
      def relink_nodes(old_tag, targets)
        links = HTM::Models::NodeTag.where(tag_id: old_tag.id).all
        links.each { relink(it, targets) }
        links.size
      end

      # Links +link+'s node to each tag in +targets+, then soft-deletes +link+
      def relink(link, targets)
        node_id = link.node_id
        targets.each { HTM::Models::NodeTag.link(node_id:, tag_id: it.id) }
        link.soft_delete!
      end

      def active_node!(id)
        HTM::Models::Node.first(id: id.to_i) || raise(ArgumentError, "no active node #{id}")
      end

      # Moves +drop+ into +keep+, then retires it with metadata merged_into
      def fold_node(keep, drop)
        absorb_node(keep, drop)
        retire_node(drop, 'merged_into' => keep.id)
      end

      # Moves +drop+'s tags, robot links and access count onto +keep+
      def absorb_node(keep, drop)
        keep_id = keep.id
        drop.tags.each { HTM::Models::NodeTag.link(node_id: keep_id, tag_id: it.id) }
        HTM::Models::RobotNode.where(node_id: drop.id).all.each { move_robot_link(it, keep_id) }
        HTM.db[:nodes].where(id: keep_id).update(access_count: Sequel[:access_count] + drop.access_count.to_i)
      end

      # Points +link+ at node +keep_id+, folding it into the robot's existing
      # link to that node when there is one
      def move_robot_link(link, keep_id)
        existing = HTM::Models::RobotNode.first(robot_id: link.robot_id, node_id: keep_id)
        if existing
          existing.update(remember_count: existing.remember_count.to_i + link.remember_count.to_i)
          link.update(deleted_at: Time.now)
        else
          link.update(node_id: keep_id)
        end
      end

      # New content means a new hash, embedding and tag set
      def rewrite_content(keep, content, ignore_ids:)
        keep_id      = keep.id
        content_hash = HTM::Models::Node.generate_content_hash(content)
        clash = HTM::Models::Node.with_deleted.where(content_hash:).exclude(id: [keep_id, *ignore_ids]).first
        raise ArgumentError, "merged content already exists as node #{clash.id}" if clash

        keep.update(content:, content_hash:, embedding: nil, embedding_dimension: nil)
        # After commit: the jobs may run on another connection
        HTM.db.after_commit do
          HTM::JobAdapter.enqueue(HTM::Jobs::GenerateEmbeddingJob, node_id: keep_id)
          HTM::JobAdapter.enqueue(HTM::Jobs::GenerateTagsJob, node_id: keep_id)
        end
      end

      def retire_node(node, metadata)
        merge_metadata(node.id, metadata)
        node.soft_delete!
      end
    end
  end
end
