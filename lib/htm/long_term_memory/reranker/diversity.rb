# frozen_string_literal: true

class HTM
  class LongTermMemory
    class Reranker
      # Maximal marginal relevance: choose one row at a time, each time the
      # one with the highest score * (1 - strength * its similarity to the
      # closest row already chosen)
      #
      # The penalty multiplies rather than subtracts, so it takes at most the
      # share +strength+ of a score: a row is overtaken only by one whose
      # score is at least 1 - strength times its own.
      #
      # @!attribute strength [Float] 0 (no change) to 1
      # @!attribute similarities [Hash{Array(Integer, Integer) => Float}] see .similarities
      #
      Diversity = Data.define(:strength, :similarities) do
        # The cosine similarity of every pair of nodes, computed by the
        # database in one query; a node without an embedding is in no pair, and
        # an embedding of zeros is similar to nothing
        #
        # @param ids [Array<Integer>]
        # @return [Hash{Array(Integer, Integer) => Float}] [lower id, higher id] => similarity, from 0 to 1
        def self.similarities(ids)
          return {} if ids.size < 2

          HTM.db.fetch(<<~SQL, ids:).to_h { [[it[:a], it[:b]], it[:similarity]] }
            WITH candidate AS MATERIALIZED (
              SELECT id, embedding, embedding_dimension FROM nodes WHERE id IN :ids AND embedding IS NOT NULL
            )
            SELECT a.id AS a, b.id AS b,
                   COALESCE(LEAST(GREATEST(1 - NULLIF(a.embedding <=> b.embedding, 'NaN'), 0), 1), 0) AS similarity
            FROM candidate a
            JOIN candidate b ON a.id < b.id AND a.embedding_dimension = b.embedding_dimension
          SQL
        end

        # @param rows [Array<Hash>] rows with 'rerank_score', best first
        # @param count [Integer] rows to choose
        # @return [Array<Hash>] the rows chosen, in that order, 'rerank_score' after the penalty
        def choose(rows, count)
          closest = Hash.new(0.0)
          left = rows.to_h { [it['id'], it] }
          Array.new([count, left.size].min) { take_best(left, closest) }
        end

        # Takes the best row out of +left+ and notes how close each row still there is to it
        #
        # @param left [Hash{Integer => Hash}] the rows not chosen yet, by id
        # @param closest [Hash{Integer => Float}] each row's highest similarity to a chosen one
        # @return [Hash] the row, 'rerank_score' after the penalty
        def take_best(left, closest)
          id, best = left.max_by { |candidate, row| penalized(row['rerank_score'], closest[candidate]) }
          left.delete(id)
          closest.update(left.keys.to_h { [it, [similarity(id, it), 0.0].max] }) { |_other, was, now| [was, now].max }
          best.merge('rerank_score' => penalized(best['rerank_score'], closest[id]))
        end

        # @param score [Float]
        # @param likeness [Float] similarity to the closest row chosen
        # @return [Float]
        def penalized(score, likeness) = score * (1.0 - (strength * likeness))

        # @return [Float] from 0 to 1; 0 when either has no comparable embedding
        def similarity(id, other) = similarities.fetch([id, other].minmax, 0.0)
      end
    end
  end
end
