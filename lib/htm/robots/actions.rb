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
      # is rewritten and re-embedded and re-tagged, and its old wording is
      # kept as a soft-deleted version node it supersedes (transition changed).
      # Entity mentions follow the wording: the kept node takes the dropped
      # nodes' mentions that its content names (absorb_node), and when it is
      # rewritten its mentions are renewed (renew_mentions).
      # Rewritten content is the robot's own conclusion: the kept node becomes
      # inferred, takes the lowest confidence among the merged nodes and
      # rests (derived_from) on the version node and the dropped nodes.
      # Dropped nodes are soft-deleted and linked merged_into the kept node.
      #
      # @param keep_id [Integer] Node that survives
      # @param drop_ids [Array<Integer>] Nodes folded into it
      # @param content [String, nil] Rewritten content for the kept node
      # @param robot_id [Integer, nil] Robot recording the links
      # @return [Hash] :kept and :dropped node ids
      #
      def merge_nodes(keep_id:, drop_ids:, content: nil, robot_id: nil)
        drop_ids = drop_ids!(keep_id, drop_ids)
        HTM.db.transaction do
          keep = active_node!(keep_id)
          drops = drop_ids.map { active_node!(it) }
          drops.each { fold_node(keep, it, robot_id) }
          widen_span(keep, drops)
          rewrite_content(keep.refresh, content, robot_id:, sources: drops) if content && content.strip != keep.content
          { kept: keep.id, dropped: drop_ids }
        end
      end

      # Retires a node whose facts a newer node contradicts
      #
      # The stale node's state stops being valid when the current one starts
      # (its valid_until is set), so recall(as_of:) before that moment still
      # finds it once restored, and the history keeps the boundary. The
      # change is recorded as a node_links row: current supersedes stale.
      #
      # @param stale_id [Integer] Node holding the outdated statement
      # @param current_id [Integer] Node holding the current statement
      # @param reason [String] Why the stale node is wrong now
      # @param transition [String, Symbol, nil] removed, restored or changed
      # @param robot_id [Integer, nil] Robot recording the change
      # @yield [Array(HTM::Models::Node, HTM::Models::Node)] optional guard, handed
      #   [stale, current] inside the transaction before anything changes; it raises to refuse
      # @return [Hash] :superseded and :by node ids
      # @raise [ArgumentError] for a self-supersede, an inactive node or an unknown transition
      #
      def supersede_node(stale_id:, current_id:, reason:, transition: nil, robot_id: nil)
        raise ArgumentError, 'a node cannot supersede itself' if stale_id.to_i == current_id.to_i

        HTM.db.transaction do
          stale   = active_node!(stale_id)
          current = active_node!(current_id)
          yield [stale, current] if block_given?
          close_validity(stale, current)
          superseded = stale.id
          by         = current.id
          retire_node(stale, from: by, to: superseded, kind: 'supersedes', reason:, transition:, robot_id:)
          { superseded:, by: }
        end
      end

      # Retires a node a newer one contradicts, as supersede_node does, unless
      # the newer node is less directly known: an inferred or hypothesis node
      # may not retire an asserted or extracted one (record a conflict instead).
      # The contradiction detector's robots supersede through this.
      #
      # @param (see #supersede_node)
      # @return [Hash] :superseded and :by node ids
      # @raise [ArgumentError] as supersede_node does, and for a weaker node retiring a stronger one
      #
      def strict_supersede_node(**) = supersede_node(**) { refuse_weaker!(*it) }

      # Records that two memories conflict and both stay: neither is clearly
      # newer or more directly known, so a person (or later evidence) decides.
      # The link is node_links kind contradicts.
      #
      # @param node_ids [Array<Integer>] the two conflicting nodes
      # @param reason [String] what they disagree about
      # @param robot_id [Integer, nil] Robot recording the conflict
      # @param process [String, Symbol] what found it (NodeLink::PROCESSES)
      # @return [Hash] :conflict with the two node ids
      # @raise [ArgumentError] unless there are two distinct active nodes
      #
      def record_conflict(node_ids:, reason:, robot_id: nil, process: :contradiction_detector)
        ids = Array(node_ids).map(&:to_i).uniq
        raise ArgumentError, 'record_conflict needs exactly two different nodes' unless ids.size == 2

        first, second = ids.map { active_node!(it).id }
        HTM::Models::NodeLink.link(from: first, to: second, kind: 'contradicts', reason:, process:, robot_id:)
        { conflict: [first, second] }
      end

      # Replaces cold nodes with one digest node that summarizes them
      #
      # The digest's event span runs from the earliest archived event to the
      # latest, so a timeframe search still finds what it summarizes. Each
      # archived node is linked archived_into the digest. The digest is
      # inferred (the robot's summary) and rests (derived_from) on the nodes
      # it archives.
      #
      # @param htm [HTM] Instance the digest is remembered through (its robot owns the digest)
      # @param node_ids [Array<Integer>] Nodes to archive
      # @param summary [String] The digest's content
      # @param confidence [Float, nil] How sure the robot is the digest is faithful (0 to 1)
      # @return [Hash] :digest node id and :archived ids
      #
      def archive_nodes(htm:, node_ids:, summary:, confidence: nil)
        nodes = Array(node_ids).map { active_node!(it) }
        validate_archive!(nodes, summary)

        digest_id = remember_digest(htm, nodes, summary, confidence)
        { digest: digest_id, archived: archive_into(digest_id, nodes, htm.robot_id) }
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

      # Retires +nodes+ into digest +digest_id+, which rests on them;
      # returns their ids
      def archive_into(digest_id, nodes, robot_id)
        ids = nodes.map(&:id)
        HTM.db.transaction do
          HTM::Epistemics.record_evidence(digest_id, ids, process: :archivist, robot_id:)
          nodes.each { retire_node(it, from: it.id, to: digest_id, kind: 'archived_into', robot_id:) }
        end
        ids
      end

      # @return [Array<Integer>] +drop_ids+ as Integers, less +keep_id+
      # @raise [ArgumentError] when that leaves none
      def drop_ids!(keep_id, drop_ids)
        ids = Array(drop_ids).map(&:to_i) - [keep_id.to_i]
        raise ArgumentError, 'merge_nodes needs at least one node to drop' if ids.empty?

        ids
      end

      # Remembers +summary+ through +htm+ as an inferred digest of +nodes+,
      # spanning their event times; returns its id
      def remember_digest(htm, nodes, summary, confidence)
        span      = HTM::EventTime.derived_from(nodes)
        digest_id = htm.remember(summary, tags: shared_tags(nodes), status: :inferred,
                                          confidence: confidence!(confidence), **span.slice(:occurred_at, :occurred_until))
        HTM.db[:nodes].where(id: digest_id).update(time_source: 'derived')
        digest_id
      end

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

      # @raise [ArgumentError] when +current+ is less directly known than +stale+
      def refuse_weaker!(stale, current)
        current_status = current.epistemic_status
        stale_status   = stale.epistemic_status
        return unless HTM::Epistemics.weaker?(current_status, stale_status)

        raise ArgumentError, "memory #{current.id} (#{current_status}) cannot retire memory #{stale.id} " \
                             "(#{stale_status}); record a conflict instead"
      end

      # @return [Float, nil] a valid confidence
      # @raise [ArgumentError] for anything but nil or a number from 0 to 1
      def confidence!(value)
        HTM::Epistemics.confidence!(value)
      rescue HTM::ValidationError => e
        raise ArgumentError, e.message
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

      # Moves +drop+ into +keep+, then retires it, linked merged_into +keep+
      def fold_node(keep, drop, robot_id)
        absorb_node(keep, drop)
        retire_node(drop, from: drop.id, to: keep.id, kind: 'merged_into', robot_id:)
      end

      # Moves +drop+'s tags, robot links and access count onto +keep+, and
      # copies its entity mentions that +keep+'s content names
      # (HTM::Models::NodeEntity.carry)
      def absorb_node(keep, drop)
        keep_id = keep.id
        drop_id = drop.id
        drop.tags.each { HTM::Models::NodeTag.link(node_id: keep_id, tag_id: it.id) }
        HTM::Models::NodeEntity.carry(keep, [drop_id])
        HTM::Models::RobotNode.where(node_id: drop_id).all.each { move_robot_link(it, keep_id) }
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

      # Columns a version node copies from the node it records
      VERSION_COLUMNS = %i[content content_hash token_count embedding embedding_dimension metadata
                           occurred_at occurred_until valid_from time_source epistemic_status confidence
                           created_at updated_at].freeze

      # New content means a new hash, embedding and tag set; the old wording
      # survives as a soft-deleted version node +keep+ supersedes. The new
      # wording is inferred from the version and +sources+.
      def rewrite_content(keep, content, robot_id: nil, sources: [])
        keep_id      = keep.id
        content_hash = HTM::Models::Node.generate_content_hash(content)
        refuse_clash!(content_hash, keep_id)
        version_id = save_version(keep_id)
        reword(keep, content, content_hash, confidence: [keep, *sources].filter_map(&:confidence).min)
        HTM::Models::NodeLink.link(from: keep_id, to: version_id, kind: 'supersedes', transition: 'changed',
                                   reason: 'rewritten by merge', robot_id:)
        HTM::Epistemics.record_evidence(keep_id, [version_id, *sources.map(&:id)], process: :consolidator, robot_id:)
        enqueue_after_commit(keep_id, [HTM::Jobs::GenerateEmbeddingJob, HTM::Jobs::GenerateTagsJob, *renew_mentions(keep, sources)])
      end

      # Queues +jobs+ for a node once the transaction commits: they may run
      # on another connection, which must see the change
      def enqueue_after_commit(node_id, jobs)
        HTM.db.after_commit { jobs.each { HTM::JobAdapter.enqueue(it, node_id:) } }
      end

      # The mentions of a reworded node describe its old wording. With
      # entity extraction on they are deleted and the node is extracted
      # again (rewrite_content queues the job). With it off nothing would
      # find them again, so the node keeps those, its own and its
      # +sources+', whose surface text the new wording still has, located
      # in it afresh.
      #
      # @return [Array<Class>] the job that extracts the node again; none with extraction off
      def renew_mentions(keep, sources)
        mentions = HTM::Models::NodeEntity
        if HTM.config.extract_entities
          mentions.for_node(keep.id).delete
          [HTM::Jobs::GenerateEntitiesJob]
        else
          mentions.carry(keep, sources.map(&:id))
          mentions.refit(keep)
          []
        end
      end

      # Gives +keep+ its new wording, inferred at +confidence+: the embedding
      # of the old wording goes, and so does the stamp saying entity
      # extraction examined it (HTM::EnrichmentStamp)
      def reword(keep, content, content_hash, confidence:)
        keep.update(content:, content_hash:, embedding: nil, embedding_dimension: nil, epistemic_status: 'inferred', confidence:)
        HTM::EnrichmentStamp.clear(keep.id, HTM::Jobs::GenerateEntitiesJob::STAMP)
      end

      # @raise [ArgumentError] when a node other than +keep_id+ already holds +content_hash+
      def refuse_clash!(content_hash, keep_id)
        node_id = Sequel[:nodes][:id]
        clash   = HTM::Models::Node.where(content_hash:).exclude(node_id => keep_id).get(node_id)
        raise ArgumentError, "merged content already exists as node #{clash}" if clash
      end

      # Copies node +id+ as it stands into a soft-deleted node whose
      # validity ends now; returns the copy's id
      def save_version(id)
        columns = VERSION_COLUMNS.map { Sequel.identifier(it) }
        now     = Sequel.function(:now)
        nodes   = HTM.db[:nodes]
        source  = nodes.where(id:).select(
          *columns,
          Sequel.function(:greatest, now, Sequel.function(:coalesce, :valid_from, :occurred_at)),
          now
        )
        nodes.returning(:id).insert([*VERSION_COLUMNS, :valid_until, :deleted_at], source).first[:id]
      end

      # Records the history link (see HTM::Models::NodeLink.link) and
      # soft-deletes the node it retires
      def retire_node(node, **link)
        HTM::Models::NodeLink.link(**link)
        node.soft_delete!
      end
    end
  end
end
