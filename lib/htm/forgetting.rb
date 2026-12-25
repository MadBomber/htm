# frozen_string_literal: true

require_relative 'namespace'
require_relative 'node_merge'

class HTM
  # Forgetting memories together with the propositions extracted from them,
  # as plain database operations.
  #
  # A proposition is a node of its own, so it is still recalled after its
  # source is gone unless it goes too. One rule decides that, for a memory
  # (HTM#forget) and for a file chunk (Node.soft_delete_chunks) alike. A
  # proposition is forgotten with its source unless
  #
  # - another live memory yields it too (a derived_from link the propositions
  #   job made), or
  # - it was also remembered directly. Every source counts one statement in
  #   nodes.restated_count and leaves one link, so a count higher than the
  #   links means it was stated by someone else than the job.
  #
  # Merged nodes (merged_into links) are one memory: what was extracted from a
  # duplicate goes with the node that absorbed it, and a source lives on in
  # that node. An archived or superseded source is retired, not live.
  #
  # Every operation holds the merge lock (HTM::NodeMerge.lock), so two
  # forgets, or a forget and a merge, never judge a proposition by a source
  # the other is removing. Storing a proposition and restoring a node share
  # the lock among themselves (.while_live, Node#restore!).
  #
  # Every operation, .purge included, covers the current namespace
  # (HTM::Namespace). An id of another one is left alone, and a link that
  # leads to another one is not followed: a source there neither supports a
  # proposition here nor takes it along.
  #
  # @example
  #   HTM::Forgetting.soft([12])       # => #<data named=[12], propositions=[13, 14]>
  #   HTM::Forgetting.permanent([12])
  #
  module Forgetting
    # What an operation removed: the ids it was given, and the propositions
    # that went with them
    Forgotten = Data.define(:named, :propositions) do
      # @return [Array<Integer>] every id removed
      def all = named + propositions
    end

    # A named proposition is stamped this much earlier than the memories
    # named with it, so that restoring one of them leaves it alone
    STAMP_GAP = 0.001

    # SQL condition on node_links +l+: made by the propositions job
    EXTRACTED = "l.kind = 'derived_from' AND l.process = 'proposition_job'"

    # CTE links: the node_links with both ends in the namespace. Inlined where
    # it is used, so each step still finds its links by index.
    LINKS = <<~SQL.chomp
      links AS NOT MATERIALIZED (
        SELECT k.* FROM node_links k
        JOIN nodes a ON a.id = k.from_node_id AND IN_NAMESPACE(a)
        JOIN nodes b ON b.id = k.to_node_id AND IN_NAMESPACE(b)
      )
    SQL

    module_function

    # Soft-deletes nodes and the propositions that go with them, with their
    # robot_nodes and node_tags. The propositions get the deleted_at of the
    # nodes, which is how Node#restore! finds them again. A proposition that
    # is named itself gets its own deleted_at, even when it was already
    # deleted: only restoring it brings it back. Any other node already
    # deleted is left as it is.
    #
    # @param ids [Array<Integer>]
    # @return [Forgotten] the active nodes soft-deleted
    #
    def soft(ids)
      removing(ids) do |rows|
        now    = Time.now
        active = rows.where(deleted_at: nil).select_order_map(:id)
        named  = rows.extracted_propositions.propositions.select_map(:id)
        going  = unsupported(candidates(active).where(deleted_at: nil), gone: active) - named
        stamp(named, now - STAMP_GAP)
        stamp((active - named) + going, now)
        Forgotten.new(named: active, propositions: going)
      end
    end

    # Permanently deletes nodes, soft-deleted ones included, and the
    # propositions that go with them. A soft-deleted proposition goes too,
    # unless restoring another of its sources would bring it back.
    #
    # @param ids [Array<Integer>]
    # @return [Forgotten]
    #
    def permanent(ids)
      removing(ids) do |rows|
        named = rows.select_order_map(:id)
        going = unsupported(candidates(named), gone: named) - named
        delete_rows(named + going)
        Forgotten.new(named:, propositions: going)
      end
    end

    # Permanently deletes every node of the namespace soft-deleted before a time. A
    # proposition forgotten with its source has the same deleted_at, so it
    # is purged with it.
    #
    # @param older_than [Time]
    # @return [Integer] nodes deleted
    #
    def purge(older_than)
      HTM.db.transaction do
        HTM::NodeMerge.lock
        delete_rows(own_rows.where { deleted_at < older_than }.select(:id))
      end
    end

    # Runs the block unless node +id+ has been forgotten, and keeps it from
    # being forgotten until the block's work is committed
    #
    # @param id [Integer]
    # @yield in a transaction
    # @return [Object, nil] the block's value; nil when the node is gone
    #
    def while_live(id)
      HTM.db.transaction do
        HTM::NodeMerge.lock_shared
        yield if live?(id)
      end
    end

    # @param id [Integer]
    # @return [Boolean] true for an active node, and for one merged into an active node
    #
    def live?(id)
      HTM::Namespace.fetch(<<~SQL, id:).any?
        WITH RECURSIVE #{LINKS}, holders(id) AS (
          SELECT CAST(:id AS bigint)
          UNION
          SELECT l.to_node_id FROM links l JOIN holders h ON l.from_node_id = h.id WHERE l.kind = 'merged_into'
        )
        SELECT 1 FROM nodes n JOIN holders h ON h.id = n.id WHERE n.deleted_at IS NULL AND IN_NAMESPACE(n) LIMIT 1
      SQL
    end

    # The propositions extracted from any of the nodes, or from a duplicate
    # merged into one, or that absorbed such a proposition; soft-deleted ones
    # included
    #
    # @param ids [Array<Integer>]
    # @return [Sequel::Dataset] of HTM::Models::Node
    #
    def candidates(ids)
      nodes = HTM::Models::Node.with_deleted
      return nodes.where(false) if ids.empty?

      found = HTM::Namespace.fetch(<<~SQL, ids:).select_map(:id)
        WITH RECURSIVE #{LINKS}, family(id) AS (
          SELECT id FROM nodes WHERE id IN :ids AND IN_NAMESPACE(nodes)
          UNION
          SELECT l.from_node_id FROM links l JOIN family f ON l.to_node_id = f.id WHERE l.kind = 'merged_into'
        ), yielded(id) AS (
          SELECT l.from_node_id FROM links l JOIN family f ON l.to_node_id = f.id WHERE #{EXTRACTED}
          UNION
          SELECT l.to_node_id FROM links l JOIN yielded y ON l.from_node_id = y.id WHERE l.kind = 'merged_into'
        )
        SELECT id FROM yielded
      SQL
      nodes.with_ids(found).extracted_propositions.propositions
    end

    # The propositions soft-deleted along with node +id+ (same deleted_at)
    # that can come back: not those whose content an active node holds now
    #
    # @param id [Integer]
    # @return [Array<Integer>]
    #
    def deleted_with(id)
      nodes   = HTM::Models::Node.with_deleted
      waiting = candidates([id]).where(deleted_at: nodes.where(id:).select(:deleted_at)).select_hash(:id, :content_hash)
      taken   = HTM::Models::Node.where(content_hash: waiting.values).select_map(:content_hash)
      waiting.reject { |_id, content_hash| taken.include?(content_hash) }.keys
    end

    # Those of the given propositions that nothing supports once the nodes
    # +gone+ are removed (see the module's rule). They are locked first, so a
    # statement of one that is being recorded is counted.
    #
    # A proposition that is already soft-deleted is also supported by a
    # source deleted together with it, whose restore would revive it.
    #
    # @param propositions [Sequel::Dataset]
    # @param gone [Array<Integer>]
    # @return [Array<Integer>]
    #
    def unsupported(propositions, gone:)
      ids = propositions.order(HTM::Models::Node::ID).for_update.select_map(HTM::Models::Node::ID)
      return [] if ids.empty?

      HTM::Namespace.fetch(<<~SQL, ids:, gone:).select_map(:id)
        WITH RECURSIVE #{LINKS}, #{origins_sql}, holders(source, id) AS (
          SELECT source, source FROM origins
          UNION
          SELECT h.source, l.to_node_id FROM links l JOIN holders h ON l.from_node_id = h.id WHERE l.kind = 'merged_into'
        )
        SELECT n.id FROM nodes n
        WHERE n.id IN :ids AND IN_NAMESPACE(n)
          AND n.restated_count <= (SELECT count(*) FROM origins o WHERE o.root = n.id)
          AND NOT EXISTS (
            SELECT 1 FROM origins o
            JOIN holders h ON h.source = o.source
            JOIN nodes s ON s.id = h.id
            WHERE o.root = n.id AND s.id NOT IN :gone
              AND (s.deleted_at IS NULL OR s.deleted_at = n.deleted_at)
          )
      SQL
    end

    # -- helpers -------------------------------------------------------------

    # The rows of nodes in the namespace, soft-deleted ones included, past the model
    def own_rows = HTM.db[:nodes].where(HTM::Namespace.condition(:nodes))

    # Yields the rows of +ids+ in a transaction that holds the merge lock
    def removing(ids)
      return Forgotten.new(named: [], propositions: []) if ids.empty?

      HTM.db.transaction do
        HTM::NodeMerge.lock
        yield HTM::Models::Node.with_deleted.with_ids(ids)
      end
    end

    # CTEs parts (root, id): each proposition of :ids and what was merged
    # into it; and origins (root, source): one row per link of the
    # propositions job from any of its parts
    def origins_sql
      <<~SQL.chomp
        parts(root, id) AS (
          SELECT id, id FROM nodes WHERE id IN :ids AND IN_NAMESPACE(nodes)
          UNION
          SELECT p.root, l.from_node_id FROM links l JOIN parts p ON l.to_node_id = p.id WHERE l.kind = 'merged_into'
        ), origins AS (
          SELECT p.root, l.to_node_id AS source FROM parts p JOIN links l ON l.from_node_id = p.id AND #{EXTRACTED}
        )
      SQL
    end

    # Soft-deletes the nodes +ids+ with their robot_nodes and node_tags
    def stamp(ids, time)
      return if ids.empty?

      HTM::Models::RobotNode.where(node_id: ids).update(deleted_at: time)
      HTM::Models::NodeTag.where(node_id: ids).update(deleted_at: time)
      own_rows.where(id: ids).update(deleted_at: time)
    end

    # Deletes node rows, whose links go with them. First what they were
    # merged into takes over their propositions' links; afterwards the
    # propositions that stay no longer count the statements that are gone.
    #
    # @param gone [Array<Integer>, Sequel::Dataset] ids of the rows
    # @return [Integer] rows deleted
    #
    def delete_rows(gone)
      before = sources_counted(losing_links(gone))
      hand_over_links(gone)
      deleted = own_rows.where(id: gone).delete
      uncount_lost(before, sources_counted(before.keys))
      deleted
    end

    # Takes the statements whose links are gone off each proposition's count
    #
    # @param before [Hash{Integer => Integer}] links of each proposition (see .sources_counted)
    # @param after [Hash{Integer => Integer}] the same, once the rows are deleted
    def uncount_lost(before, after)
      before.keys.group_by { before[it] - after.fetch(it, 0) }.each do |count, ids|
        uncount_statements(ids, count) if count.positive?
      end
    end

    # Propositions not in +gone+ with a link, their own or that of a
    # proposition merged into them, that ends at a node in +gone+
    def losing_links(gone)
      HTM::Namespace.fetch(<<~SQL, gone:).select_map(:id)
        WITH RECURSIVE #{LINKS}, touched(id) AS (
          SELECT l.from_node_id FROM links l WHERE #{EXTRACTED} AND l.to_node_id IN :gone
          UNION
          SELECT l.from_node_id FROM links l WHERE #{EXTRACTED} AND l.from_node_id IN :gone
        ), keepers(id) AS (
          SELECT id FROM touched
          UNION
          SELECT l.to_node_id FROM links l JOIN keepers k ON l.from_node_id = k.id WHERE l.kind = 'merged_into'
        )
        SELECT id FROM keepers WHERE id NOT IN :gone
      SQL
    end

    # How many links of the propositions job each proposition has, with
    # those of the propositions merged into it
    #
    # @return [Hash{Integer => Integer}] propositions with none are left out
    def sources_counted(ids)
      return {} if ids.empty?

      HTM::Namespace.fetch("WITH RECURSIVE #{LINKS}, #{origins_sql} SELECT root, count(*) AS links FROM origins GROUP BY root", ids:)
                    .to_hash(:root, :links)
    end

    # Copies the propositions job's links of the nodes in +gone+ to the
    # nodes they were merged into, so that those are still known as the
    # source (or the proposition) once the merged row is deleted
    def hand_over_links(gone)
      HTM.db.execute_dui(HTM::Namespace.fetch(<<~SQL, gone:).sql)
        WITH RECURSIVE #{LINKS}, heirs(id, heir) AS (
          SELECT l.from_node_id, l.to_node_id FROM links l WHERE l.kind = 'merged_into' AND l.from_node_id IN :gone
          UNION
          SELECT h.id, l.to_node_id FROM links l JOIN heirs h ON l.from_node_id = h.heir
          WHERE l.kind = 'merged_into' AND h.heir IN :gone
        ), moved AS (
          SELECT COALESCE(p.heir, l.from_node_id) AS from_id, COALESCE(s.heir, l.to_node_id) AS to_id,
                 p.heir AS proposition_heir, l.*
          FROM links l
          LEFT JOIN heirs p ON p.id = l.from_node_id AND p.heir NOT IN :gone
          LEFT JOIN heirs s ON s.id = l.to_node_id AND s.heir NOT IN :gone
          WHERE #{EXTRACTED} AND (l.from_node_id IN :gone OR l.to_node_id IN :gone)
            AND (p.id IS NOT NULL OR s.id IS NOT NULL)
        )
        INSERT INTO node_links (from_node_id, to_node_id, kind, process, reason, robot_id, created_at)
        SELECT m.from_id, m.to_id, m.kind, m.process, m.reason, m.robot_id, m.created_at
        FROM moved m
        WHERE m.from_id <> m.to_id AND m.from_id NOT IN :gone AND m.to_id NOT IN :gone
          AND (m.proposition_heir IS NULL
               OR EXISTS (SELECT 1 FROM links l WHERE l.from_node_id = m.proposition_heir AND #{EXTRACTED}))
        ON CONFLICT DO NOTHING
      SQL
    end

    # Takes +count+ statements off the restated_count of the nodes +ids+
    #
    # @return [Integer] rows updated
    def uncount_statements(ids, count)
      own_rows.where(id: ids).update(restated_count: Sequel.function(:greatest, Sequel[:restated_count] - count, 1))
    end
  end
end
