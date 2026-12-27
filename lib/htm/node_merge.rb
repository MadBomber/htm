# frozen_string_literal: true

class HTM
  # Folding duplicate nodes into the node that survives them: plain
  # database operations, shared by the consolidator's merge
  # (HTM::Robots::Actions.merge_nodes) and the write-time merge of near
  # duplicates (HTM::NearDuplicate).
  #
  # The kept node takes each dropped node's tags, robot links, access count
  # and restated count, and the entity mentions its own content names; its
  # event span widens to cover theirs. A dropped node is soft-deleted and
  # linked merged_into the kept node, so HTM#restore and HTM#timeline work
  # on it.
  #
  # Every merge takes one transaction-scoped advisory lock (.lock), so two
  # merges never run at once: a caller that takes the lock first and then
  # reads its nodes sees what the merge before it did.
  #
  # @example
  #   HTM.db.transaction do
  #     HTM::NodeMerge.lock
  #     HTM::NodeMerge.fold(keep, [duplicate], process: :dedup, reason: 'near-duplicate')
  #   end
  #
  module NodeMerge
    # The advisory lock every node merge holds (an arbitrary number, HTM's own)
    LOCK_KEY = 4_135_001

    module_function

    # Waits for the merge lock and holds it until the surrounding
    # transaction ends. Taking it again in the same transaction is harmless.
    #
    # Forgetting takes it too (HTM::Forgetting). It is one lock for all
    # namespaces (HTM::Namespace); the lock on a text is one for each.
    #
    # @return [void]
    #
    def lock
      HTM.db.get(Sequel.function(:pg_advisory_xact_lock, LOCK_KEY))
      nil
    end

    # Takes the merge lock shared, for storing a proposition or restoring a
    # node: these wait for a merge or a forget, and it for them, but not for
    # one another. A transaction that holds it shared must not call .lock.
    #
    # Lock order: this lock comes before the creation lock of a node's text
    # (HTM::CreationLock.hold(:node, ...)). Asked for the other way round, a
    # job that holds this one and wants the text, a caller that holds the
    # text and queues here, and a forget queued between them wait for each
    # other, and PostgreSQL may cancel the forget.
    #
    # @return [void]
    #
    def lock_shared
      HTM.db.get(Sequel.function(:pg_advisory_xact_lock_shared, LOCK_KEY))
      nil
    end

    # Folds +drops+ into +keep+ in one transaction, under the merge lock
    #
    # @param keep [HTM::Models::Node] the node that survives (active)
    # @param drops [Array<HTM::Models::Node>] the nodes folded into it (active)
    # @param link [Hash] details of each merged_into link: robot_id:, process:, reason:
    #   (see HTM::Models::NodeLink.link_values)
    # @return [Array<Integer>] the dropped nodes' ids
    #
    def fold(keep, drops, **link)
      HTM.db.transaction do
        lock
        drops.each { fold_node(keep, it, **link) }
        widen_span(keep, drops)
      end
      drops.map(&:id)
    end

    # Moves +drop+ into +keep+, then soft-deletes it, linked merged_into +keep+.
    # What failed on +drop+ (HTM::StepFailures) is dropped: +keep+ stands for it.
    #
    # @param keep [HTM::Models::Node]
    # @param drop [HTM::Models::Node]
    # @param link [Hash] details of the merged_into link
    # @return [void]
    #
    def fold_node(keep, drop, **link)
      absorb_node(keep, drop)
      drop_id = drop.id
      HTM::Models::NodeLink.link(from: drop_id, to: keep.id, kind: 'merged_into', **link)
      HTM.db[:step_failures].where(node_id: drop_id).delete
      drop.soft_delete!
    end

    # Moves +drop+'s tags, robot links, access count and restated count onto
    # +keep+, and copies its entity mentions that +keep+'s content names
    # (HTM::Models::NodeEntity.carry)
    #
    # @param keep [HTM::Models::Node]
    # @param drop [HTM::Models::Node]
    # @return [void]
    #
    def absorb_node(keep, drop)
      keep_id = keep.id
      drop_id = drop.id
      drop.tags.each { HTM::Models::NodeTag.link(node_id: keep_id, tag_id: it.id) }
      HTM::Models::NodeEntity.carry(keep, [drop_id])
      HTM::Models::RobotNode.where(node_id: drop_id).all.each { move_robot_link(it, keep_id) }
      add_counts(keep_id, drop)
    end

    # Adds +drop+'s access count and restated count to node +keep_id+, and
    # gives it the later of the two last_accessed times, without touching
    # updated_at
    #
    # @param keep_id [Integer]
    # @param drop [HTM::Models::Node] read afresh, so a count changed since it was loaded is not lost
    # @return [Integer] rows updated
    #
    def add_counts(keep_id, drop)
      nodes = HTM.db[:nodes]
      counts = nodes.where(id: drop.id).get(%i[access_count restated_count last_accessed])
      nodes.where(id: keep_id).update(
        access_count: Sequel[:access_count] + counts[0].to_i,
        restated_count: Sequel[:restated_count] + counts[1].to_i,
        last_accessed: Sequel.function(:greatest, :last_accessed, counts[2])
      )
    end

    # Points +link+ at node +keep_id+, folding it into the robot's existing
    # link to that node when there is one
    #
    # @param link [HTM::Models::RobotNode]
    # @param keep_id [Integer]
    # @return [void]
    #
    def move_robot_link(link, keep_id)
      existing = HTM::Models::RobotNode.first(robot_id: link.robot_id, node_id: keep_id)
      if existing
        existing.update(remember_count: existing.remember_count.to_i + link.remember_count.to_i)
        link.update(deleted_at: Time.now)
      else
        link.update(node_id: keep_id)
      end
    end

    # Stretches +keep+'s event span over +drops+' (earliest start, latest
    # end), without touching updated_at
    #
    # @param keep [HTM::Models::Node]
    # @param drops [Array<HTM::Models::Node>]
    # @return [void]
    #
    def widen_span(keep, drops)
      span = HTM::EventTime.derived_from([keep, *drops])
      return if span[:occurred_at] == keep.occurred_at && span[:occurred_until] == keep.occurred_until

      HTM.db[:nodes].where(id: keep.id).update(span.slice(:occurred_at, :occurred_until, :time_source))
    end
  end
end
