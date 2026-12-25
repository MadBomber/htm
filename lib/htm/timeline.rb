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
    MAX_DEPTH     = 25

    # A retired node's status, and how its retirement reads (newer node id,
    # date), by the kind of link that retired it
    RETIRED = {
      'supersedes'    => { status: 'superseded', note: 'superseded by #%<id>s on %<date>s' },
      'merged_into'   => { status: 'merged', note: 'merged into #%<id>s on %<date>s' },
      'archived_into' => { status: 'archived', note: 'archived into digest #%<id>s on %<date>s' }
    }.freeze

    # Sort rank: a transition at the same moment comes before the state it starts
    RANK = { 'transition' => 0, 'state' => 1 }.freeze

    FAR_FUTURE = Time.utc(9999)

    # Extra walk condition by direction; :older follows a link only from the
    # node holding the newer state to the older
    DIRECTIONS = {
      both: '',
      older: <<~SQL.strip
        AND ((l.kind = 'supersedes' AND l.from_node_id = w.id)
             OR (l.kind IN ('merged_into', 'archived_into') AND l.to_node_id = w.id))
      SQL
    }.freeze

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
          WHERE w.depth < ? #{DIRECTIONS.fetch(direction)}
        )
        SELECT id, min(depth) AS depth FROM walk GROUP BY id
      SQL
      HTM.db.fetch(sql, Sequel.pg_array(seeds, :bigint), max_depth.to_i).to_h { [it[:id], it[:depth]] }
    end

    # The timeline of the history +seed_ids+ belong to
    #
    # @param seed_ids [Array<Integer>] nodes in the history
    # @param options [Hash] max_depth: links to follow at most, direction: (see #walk)
    # @return [Array<Hash>] state and transition entries in time order
    #
    def entries(seed_ids, **)
      nodes = nodes_by_id(walk(seed_ids, **).keys)
      ids   = nodes.keys
      links = HTM::Models::NodeLink.history.where(from_node_id: ids, to_node_id: ids).order(:id).all
      retired_by = links.to_h { [it.older_id, it] }

      states = nodes.map { |id, node| state_entry(node, retired_by[id]) }
      (states + links.map { transition_entry(it, nodes) }).sort_by { sort_key(it) }
    end

    # @return [Hash{Integer => HTM::Models::Node}] the nodes with +ids+, soft-deleted or not
    def nodes_by_id(ids) = HTM::Models::Node.with_deleted.with_ids(ids).all.to_h { [it.id, it] }

    # Separate timelines for +seed_ids+, one per history (seeds in the same
    # history share one), in the order of the seeds
    #
    # @param seed_ids [Array<Integer>]
    # @param options [Hash] max_depth: links to follow at most (see #walk)
    # @return [Array<Hash>] { node_ids: [Integer], entries: [Hash] } per history
    #
    def histories(seed_ids, **)
      covered = []
      Array(seed_ids).map(&:to_i).uniq.filter_map do |seed|
        next if covered.include?(seed)

        history([seed], **).tap { covered.concat(it[:node_ids]) }
      end
    end

    # One timeline for all of +seed_ids+, whatever histories they belong to:
    # how HTM#timeline(entity:) tells an entity's story from its nodes
    #
    # @param seed_ids [Array<Integer>]
    # @param options [Hash] max_depth: and direction: (see #walk)
    # @return [Hash] { node_ids: [Integer], entries: [Hash] } with the entries in time order
    #
    def history(seed_ids, **)
      entries = entries(seed_ids, **)
      { node_ids: entries.select { it[:type] == 'state' }.map { it[:node_id] }, entries: }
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
      ids  = rows.map { |row| row['id'].to_i }
      seen = ids.dup
      rows.zip(ids).flat_map do |row, id|
        older = predecessors(id, max_depth:).to_h { [it['id'], it] }.except(*seen)
        seen.concat(older.keys)
        [row.merge('status' => 'current'), *older.values]
      end
    end

    # The earlier states +node_id+ replaced, nearest first, as recall rows
    #
    # @return [Array<Hash>]
    def predecessors(node_id, max_depth: MAX_DEPTH)
      depths = walk([node_id], max_depth:, direction: :older).except(node_id)
      return [] if depths.empty?

      ids = depths.keys
      retired = retirements(ids)
      nodes_by_id(ids).sort_by { |id, node| [depths[id], -(node.deleted_at || FAR_FUTURE).to_f] }
                      .map { |id, node| history_row(node, retired[id]) }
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
      older = nodes_by_id(links.map(&:older_id))
      links.to_h { [it.older_id, [it, transition_time(it, older)]] }
    end

    # "(superseded by #41 on 2026-03-03, removed: reason)" and the like
    def note(link, at)
      text = format(RETIRED.fetch(link.kind)[:note], id: link.newer_id, date: at&.strftime('%Y-%m-%d'))
      transition = link.transition
      reason = link.reason
      text += ", #{transition}" if transition
      text += ": #{reason}" if reason
      "(#{text})"
    end

    # When a change happened: where the older state's validity ended, else
    # when the link was recorded
    #
    # @param nodes [Hash{Integer => HTM::Models::Node}] nodes by id, the link's older node among them
    def transition_time(link, nodes) = nodes[link.older_id]&.valid_until || link.created_at

    def state_entry(node, retired_by)
      valid_from  = node.valid_from
      occurred_at = node.occurred_at
      {
        type: 'state', node_id: node.id, content: node.content, status: status(node, retired_by),
        epistemic_status: node.epistemic_status, confidence: node.confidence,
        at: valid_from || occurred_at, valid_from:, valid_until: node.valid_until,
        occurred_at:, recorded_at: node.created_at, deleted_at: node.deleted_at
      }
    end

    def transition_entry(link, nodes)
      {
        type: 'transition', kind: link.kind, transition: link.transition, at: transition_time(link, nodes),
        node_id: link.newer_id, replaces: link.older_id, reason: link.reason, robot_id: link.robot_id
      }
    end

    # current, superseded, merged, archived or deleted
    def status(node, retired_by)
      return 'current' unless node.deleted?

      retired_by ? RETIRED.fetch(retired_by.kind)[:status] : 'deleted'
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
