# frozen_string_literal: true

class HTM
  class Profile
    # The nodes profile entries cite, and which of them still count.
    #
    # A source counts while it is an active node. One the consolidator or
    # the archivist folded into another node (a merged_into or archived_into
    # link) counts through the node that replaced it, since that node carries
    # the fact. A node that was forgotten or superseded does not count: what
    # it said was withdrawn or is no longer true.
    module Sources
      # Longest chain of merged_into / archived_into links followed
      MAX_CHAIN = 20

      # Of the node ids bound to it, those that are active or were folded,
      # directly or through further folded nodes, into an active node
      LIVE_SQL = <<~SQL
        WITH RECURSIVE chain(source_id, node_id, depth) AS (
          SELECT id, id, 0 FROM nodes WHERE id IN :ids AND IN_NAMESPACE(nodes)
          UNION
          SELECT c.source_id, l.to_node_id, c.depth + 1
          FROM chain c
          JOIN nodes gone ON gone.id = c.node_id AND gone.deleted_at IS NOT NULL
          JOIN node_links l ON l.from_node_id = c.node_id AND l.kind IN ('merged_into', 'archived_into')
          WHERE c.depth < :max_chain
        )
        SELECT DISTINCT c.source_id
        FROM chain c JOIN nodes n ON n.id = c.node_id
        WHERE n.deleted_at IS NULL AND IN_NAMESPACE(n)
        ORDER BY c.source_id
      SQL

      module_function

      # @param ids [Array<Integer>] node ids
      # @return [Array<Integer>] those that still count as sources, sorted
      def live(ids)
        ids = Array(ids).map(&:to_i).uniq
        return [] if ids.empty?

        HTM::Namespace.fetch(LIVE_SQL, ids:, max_chain: MAX_CHAIN).select_map(:source_id)
      end

      # @param ids [Array<Integer>] node ids
      # @return [Array<Integer>] those that are active nodes, sorted
      def active(ids)
        ids = Array(ids).map(&:to_i).uniq
        ids.empty? ? [] : HTM::Models::Node.where(id: ids).select_order_map(:id)
      end

      # Source node ids as a caller gives them, as distinct positive Integers
      #
      # @param value [Array<Integer, String>, Integer, String, nil]
      # @return [Array<Integer>] sorted
      # @raise [HTM::ProfileError] (:invalid_source) for anything that is not a positive whole number
      def ids!(value)
        Array(value).map { Integer(it.to_s, 10) }.tap { |ids| raise ArgumentError if ids.any? { it < 1 } }.uniq.sort
      rescue ArgumentError, TypeError
        raise HTM::ProfileError.new("sources must be node ids (got #{value.inspect})", reason: :invalid_source)
      end
    end
  end
end
