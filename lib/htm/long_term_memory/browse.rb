# frozen_string_literal: true

class HTM
  class LongTermMemory
    # A search without words: the nodes that pass the filters, latest first
    # on their time axis. Nothing is embedded and no model is asked.
    module Browse
      # Most rows returned
      MAX_LIMIT = 1000

      # @param filters [HTM::SearchFilters]
      # @param limit [Integer] Maximum results (capped at MAX_LIMIT)
      # @param offset [Integer] results to skip
      # @param explain [Boolean, nil] true adds 'explain' to each node, naming no search (see SearchExplanation)
      # @return [Array<Hash>] Matching nodes; each is recorded as accessed, cached result or not
      #
      def browse(filters:, limit: 20, offset: 0, explain: nil)
        safe_limit = limit.to_i.clamp(1, MAX_LIMIT)

        rows = HTM::Telemetry.measure(HTM::Telemetry.search_latency, 'strategy' => 'browse') do
          @cache.fetch(:browse, safe_limit, offset, *filters.cache_key) do
            fetch_candidates_by_timeframe(filters:, limit: safe_limit, offset:)
          end
        end
        accessed(SearchExplanation.for(explain).single(rows, :recent, offset))
      end
    end
  end
end
