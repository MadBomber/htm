# frozen_string_literal: true

class HTM
  class LongTermMemory
    # One page of a hybrid search
    #
    # Reranking compares the best rows with each other, so the order depends
    # on how many are compared. Every page of the same size compares the same
    # ones, the pool; the rows below it follow in fused order. No row is on
    # two pages or on none. A page can have fewer rows than its limit, since
    # reranking folds a proposition into the memory it came from.
    #
    # @!attribute reranker [Reranker, Reranker::FusedOrder]
    # @!attribute limit [Integer] rows on a page
    # @!attribute offset [Integer] rows before the page
    RerankedPage = Data.define(:reranker, :limit, :offset) do
      # @param query [String]
      # @param fused [Array<Hash>] rows in fused order, from the first one on
      # @param now [Time] when their ages are measured
      # @return [Array<Hash>]
      def rows(query, fused, now:)
        pool = reranker.pool(limit)
        past = offset + limit
        best = offset < pool ? reranker.call(query, fused.first(pool), limit: [past, pool].min, now:).drop(offset) : []
        best + fused[[offset, pool].max...[past, pool].max].to_a
      end
    end
  end
end
