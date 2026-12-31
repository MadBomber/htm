# frozen_string_literal: true

class HTM
  class LongTermMemory
    class Reranker
      # What the stage needs of the candidates that their rows do not carry,
      # read in one query
      #
      # @!attribute known [Hash{Integer => Hash}] node id => :confidence (1.0
      #   when unrated, as for min_confidence) and :sources, the candidates a
      #   proposition is derived from
      #
      Facts = Data.define(:known) do
        # @param rows [Array<Hash>] candidates
        # @return [Facts]
        def self.of(rows)
          new(known: HTM::Namespace.fetch(<<~SQL, ids: rows.map { it['id'] }).as_hash(:id))
            SELECT n.id, COALESCE(n.confidence, 1.0) AS confidence,
                   ARRAY(SELECT l.to_node_id FROM node_links l
                         WHERE l.from_node_id = n.id AND l.kind = 'derived_from' AND l.process = 'proposition_job'
                           AND l.to_node_id IN :ids) AS sources
            FROM nodes n
            WHERE n.id IN :ids AND IN_NAMESPACE(n)
          SQL
        end

        # @param row [Hash]
        # @return [Float, nil] the candidate's confidence; nil for a node no longer there
        def confidence(row) = known.dig(row['id'], :confidence)

        # Leave out each row whose proposition or source ranks above it
        #
        # @param rows [Array<Hash>] rows, best first
        # @return [Array<Hash>] the rows kept, one with something folded into
        #   it copied with 'collapsed' => [{ 'id' =>, 'content' => }, ...]
        def collapse(rows)
          by_id = rows.to_h { [it['id'], it] }
          groups(by_id.keys).map { |ids| self.class.fold(*by_id.values_at(*ids)) }
        end

        # @param ids [Array<Integer>] candidates, best first
        # @return [Array<Array<Integer>>] each candidate to keep, followed by
        #   the ones below it that say the same
        def groups(ids)
          kept = []
          ids.group_by { |id| same_as(id, kept) || kept.push(id).last }.values
        end

        # @param row [Hash] the row to keep
        # @param others [Array<Hash>] the rows folded into it
        # @return [Hash] the row, or a copy that lists the others under 'collapsed'
        def self.fold(row, *others)
          return row if others.empty?

          row.merge('collapsed' => others.map { it.slice('id', 'content') })
        end

        # @return [Integer, nil] the first of +kept+ that is the node's proposition or source
        def same_as(id, kept) = kept.find { related?(it, id) }

        # @return [Boolean] true when one node is a proposition of the other
        def related?(one, other) = sources(one).include?(other) || sources(other).include?(one)

        # @param id [Integer] a candidate's node id
        # @return [Array<Integer>] the candidates it is derived from
        def sources(id) = known.dig(id, :sources).to_a
      end
    end
  end
end
