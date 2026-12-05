# frozen_string_literal: true

class HTM
  # The history of a memory: the states it went through and the changes
  # (supersede, merge, archive) between them.
  #
  # History lives in node_links (see HTM::Models::NodeLink). Retired states
  # are soft-deleted nodes, so a recall never returns them by accident; the
  # timeline walks the links through them on purpose.
  #
  # A timeline is a list of entries in time order:
  #
  # - state:      { type: 'state', node_id:, content:, status:, at:, valid_from:,
  #                 valid_until:, occurred_at:, recorded_at:, deleted_at: }
  # - transition: { type: 'transition', kind:, transition:, at:, node_id:,
  #                 replaces:, reason:, robot_id: }
  #
  # A state's status is current (active), superseded, merged, archived or
  # deleted (forgotten without a history link). A transition's node_id is the
  # node holding the newer state and replaces the one it retired.
  module Timeline
    HISTORY_KINDS = %w[supersedes merged_into archived_into].freeze
    MAX_DEPTH     = 25

    # Status of a retired node, by the kind of link that retired it
    RETIRED_STATUS = { 'supersedes' => 'superseded', 'merged_into' => 'merged', 'archived_into' => 'archived' }.freeze

    # Sort rank: a transition at the same moment comes before the state it starts
    RANK = { 'transition' => 0, 'state' => 1 }.freeze

    FAR_FUTURE = Time.utc(9999)

    module_function

    # Node ids linked to +seed_ids+ through history links, with the number of
    # links walked to reach each
    #
    # @param seed_ids [Array<Integer>] nodes to start from
    # @param max_depth [Integer] links to follow at most (cycles stop here)
    # @param direction [Symbol] :both, or :older for the states each seed replaced
    # @return [Hash{Integer => Integer}] node id => depth
    #
    def walk(seed_ids, max_depth: MAX_DEPTH, direction: :both)
      seeds = Array(seed_ids).map(&:to_i).uniq
      return {} if seeds.empty?

      sql = <<~SQL
        WITH RECURSIVE walk(id, depth) AS (
          SELECT s.id, 0 FROM unnest(?::bigint[]) AS s(id)
          UNION
          SELECT nxt.id, w.depth + 1
          FROM walk w
          JOIN node_links l ON l.kind IN ('supersedes', 'merged_into', 'archived_into')
                           AND (l.from_node_id = w.id OR l.to_node_id = w.id)
          CROSS JOIN LATERAL (
            SELECT CASE WHEN l.from_node_id = w.id THEN l.to_node_id ELSE l.from_node_id END AS id
          ) nxt
          WHERE w.depth < ? #{older_only_sql if direction == :older}
        )
        SELECT id, min(depth) AS depth FROM walk GROUP BY id
      SQL
      HTM.db.fetch(sql, Sequel.pg_array(seeds, :bigint), max_depth.to_i).to_h { [it[:id], it[:depth]] }
    end

    # Follows a link only from the node holding the newer state to the older
    def older_only_sql
      <<~SQL.strip
        AND ((l.kind = 'supersedes' AND l.from_node_id = w.id)
             OR (l.kind IN ('merged_into', 'archived_into') AND l.to_node_id = w.id))
      SQL
    end

    # The timeline of the history +seed_ids+ belong to
    #
    # @param seed_ids [Array<Integer>] nodes in the history
    # @param max_depth [Integer] links to follow at most
    # @return [Array<Hash>] state and transition entries in time order
    #
    def entries(seed_ids, max_depth: MAX_DEPTH)
      ids   = walk(seed_ids, max_depth:).keys
      nodes = HTM::Models::Node.with_deleted.where(Sequel[:nodes][:id] => ids).all.to_h { [it.id, it] }
      links = HTM::Models::NodeLink.history.where(from_node_id: ids, to_node_id: ids).order(:id).all
      retired_by = links.to_h { [it.older_id, it] }

      states      = nodes.values.map { state_entry(it, retired_by[it.id]) }
      transitions = links.map { transition_entry(it, nodes[it.older_id]) }
      (states + transitions).sort_by { sort_key(it) }
    end

    # Separate timelines for +seed_ids+, one per history (seeds in the same
    # history share one), in the order of the seeds
    #
    # @param seed_ids [Array<Integer>]
    # @param max_depth [Integer]
    # @return [Array<Hash>] { node_ids: [Integer], entries: [Hash] } per history
    #
    def histories(seed_ids, max_depth: MAX_DEPTH)
      covered = []
      Array(seed_ids).map(&:to_i).uniq.filter_map do |seed|
        next if covered.include?(seed)

        entries  = entries([seed], max_depth:)
        node_ids = entries.select { it[:type] == 'state' }.map { it[:node_id] }
        covered.concat(node_ids)
        { node_ids:, entries: }
      end
    end

    # Recall rows with the states each one replaced inserted after it.
    # Every row gains 'status'; the earlier states also gain 'history_note'
    # ("(superseded by #41 on 2026-03-03: moved to Berlin)") and are
    # soft-deleted nodes, never returned by a plain recall.
    #
    # @param rows [Array<Hash>] recall rows (string keys, with 'id')
    # @param max_depth [Integer] links to follow at most
    # @return [Array<Hash>]
    #
    def with_history(rows, max_depth: MAX_DEPTH)
      seen = rows.map { it['id'].to_i }
      rows.flat_map do |row|
        older = predecessors(row['id'].to_i, max_depth:).reject { seen.include?(it['id']) }
        seen.concat(older.map { it['id'] })
        [row.merge('status' => 'current'), *older]
      end
    end

    # The earlier states +node_id+ replaced, nearest first, as recall rows
    #
    # @return [Array<Hash>]
    def predecessors(node_id, max_depth: MAX_DEPTH)
      depths = walk([node_id], max_depth:, direction: :older).except(node_id)
      return [] if depths.empty?

      retired = retirements(depths.keys)
      HTM::Models::Node.with_deleted.where(Sequel[:nodes][:id] => depths.keys).all
                       .sort_by { [depths[it.id], -(it.deleted_at || FAR_FUTURE).to_f] }
                       .map { history_row(it, retired[it.id]) }
    end

    # Notes for the retired nodes among +ids+
    #
    # @param ids [Array<Integer>]
    # @return [Hash{Integer => String}] node id => "(superseded by #41 on 2026-03-03: reason)"
    #
    def retirement_notes(ids) = retirements(ids).transform_values { note(*it) }

    # The link that retired each of +ids+, with when it happened
    #
    # @param ids [Array<Integer>]
    # @return [Hash{Integer => Array(NodeLink, Time)}]
    #
    def retirements(ids)
      ids = Array(ids).map(&:to_i)
      return {} if ids.empty?

      links = HTM::Models::NodeLink.history.where(
        Sequel.|(
          Sequel.&({ kind: 'supersedes' }, { to_node_id: ids }),
          Sequel.&({ kind: %w[merged_into archived_into] }, { from_node_id: ids })
        )
      ).order(:id).all
      older = HTM::Models::Node.with_deleted.where(Sequel[:nodes][:id] => links.map(&:older_id)).all.to_h { [it.id, it] }
      links.to_h { [it.older_id, [it, transition_time(it, older[it.older_id])]] }
    end

    # "(superseded by #41 on 2026-03-03, removed: reason)" and the like
    def note(link, at)
      date = at&.strftime('%Y-%m-%d')
      text = case link.kind
             when 'supersedes' then "superseded by ##{link.newer_id} on #{date}"
             when 'merged_into' then "merged into ##{link.newer_id} on #{date}"
             else "archived into digest ##{link.newer_id} on #{date}"
             end
      text += ", #{link.transition}" if link.transition
      text += ": #{link.reason}" if link.reason
      "(#{text})"
    end

    # When a change happened: where the older state's validity ended, else
    # when the link was recorded
    def transition_time(link, older) = older&.valid_until || link.created_at

    def state_entry(node, retired_by)
      {
        type: 'state', node_id: node.id, content: node.content, status: status(node, retired_by),
        epistemic_status: node.epistemic_status, confidence: node.confidence,
        at: node.valid_from || node.occurred_at, valid_from: node.valid_from, valid_until: node.valid_until,
        occurred_at: node.occurred_at, recorded_at: node.created_at, deleted_at: node.deleted_at
      }
    end

    def transition_entry(link, older)
      {
        type: 'transition', kind: link.kind, transition: link.transition, at: transition_time(link, older),
        node_id: link.newer_id, replaces: link.older_id, reason: link.reason, robot_id: link.robot_id
      }
    end

    # current, superseded, merged, archived or deleted
    def status(node, retired_by)
      return 'current' unless node.deleted?

      retired_by ? RETIRED_STATUS.fetch(retired_by.kind) : 'deleted'
    end

    def sort_key(entry)
      [entry[:at], RANK.fetch(entry[:type]), entry[:valid_until] || FAR_FUTURE, entry[:node_id]]
    end

    # An earlier state as a recall row
    #
    # @param node [HTM::Models::Node]
    # @param retirement [Array(NodeLink, Time), nil] see #retirements
    def history_row(node, retirement)
      link = retirement&.first
      row  = node.values.except(:embedding).transform_keys(&:to_s)
      row.merge('status' => status(node, link), 'history_note' => retirement && note(*retirement))
    end
  end
end
