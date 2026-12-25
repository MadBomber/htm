# frozen_string_literal: true

class HTM
  class LongTermMemory
    class Reranker
      # In place of a Reranker when a search is to keep the fused order: the
      # same calls, changing nothing
      module FusedOrder
        class << self
          # @return [Integer] the limit itself
          def pool(limit) = limit

          # @return [Array] nothing the result depends on
          def cache_key = []

          # @return [Array<Hash>] the rows given
          def call(_query, rows, **) = rows

          # @return [Array<Hash>] the rows, explained without an adjustment
          def explain(explanation, rows) = explanation.hybrid(rows)
        end
      end
    end
  end
end
