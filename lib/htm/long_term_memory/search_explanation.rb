# frozen_string_literal: true

class HTM
  class LongTermMemory
    # Why a search returned a row: the 'explain' hash of recall(explain: true)
    #
    # Each explained row gains
    #
    #   'explain' => {
    #     'strategy'    => 'hybrid',            # the search that ran: 'hybrid', 'vector' or 'fulltext'
    #     'searches'    => {                    # one entry for each search that found the node
    #       'fulltext' => { 'rank' => 3, 'score' => 1.06, 'score_name' => 'text_rank', 'rrf_term' => 0.0159 },
    #       'tags'     => { 'rank' => 1, 'score' => 2, 'score_name' => 'tag_match_count',
    #                       'matched_tags' => ['database:postgresql'], 'rrf_term' => 0.0164 }
    #     },
    #     'rrf_score'   => 0.0323,              # the fused score; nil when one search ran alone
    #     'adjustments' => []                   # what changed the order after the search, in the order applied
    #   }
    #
    # 'rank' is the node's 1-based rank in that search and 'score' the raw
    # score the search ranked it on, named by 'score_name'. A score that is a
    # list (the tags a node matched) counts as its size and is kept under its
    # own name. 'rrf_term' is what the search added to the RRF score,
    # 1 / (RRF_K + rank); a search that ran alone has none.
    #
    # 'adjustments' holds one { 'stage' => name, 'score' => value } for each
    # stage that scored the row again after the search: 'relevance'
    # (with_relevance) and 'rerank' (hybrid search, see Reranker).
    #
    # The hybrid entries are built from HybridSearch::RrfSql::SOURCES, so a
    # search added there is explained without a change here.
    #
    # Nothing here queries the database or changes a row it is given: the
    # rows of a cached search stay as they were cached.
    #
    # A search asks SearchExplanation.for(explain) for what to do with its
    # rows: this module when explain is true, otherwise Unexplained, which
    # answers the same calls by handing the rows back.
    #
    module SearchExplanation
      # For a search that ran alone: the row column holding its raw score, and the score's name
      SINGLE_SCORES = { 'vector' => %w[similarity similarity], 'fulltext' => %w[rank text_rank] }.freeze

      # What a search that was not asked to explain does with its rows: nothing
      module Unexplained
        class << self
          # @return [Array<Hash>] the rows given
          def hybrid(rows, **) = rows

          # @return [Array<Hash>] the rows given
          def single(rows, _strategy, _offset = 0) = rows

          # @return [Array<Hash>] the rows given
          def candidates(rows) = rows

          # @return [Array<Hash>] the rows given
          def adjusted(rows, _stage, _score_key) = rows
        end
      end

      # What explains a search's rows, by the search's explain: value
      BY_OPTION = { true => self }.freeze

      class << self
        # @param explain [Object] a search's explain: option
        # @return [Module] SearchExplanation for true, otherwise Unexplained
        #
        def for(explain) = BY_OPTION.fetch(explain, Unexplained)

        # Explain the rows of one search that is known only by its rows: the
        # candidates of search_with_relevance, which come from vector search,
        # full-text search or neither
        #
        # @param rows [Array<Hash>] the rows of one search, best first
        # @return [Array<Hash>] copies of the rows, each with 'explain' (see .single)
        #
        def candidates(rows) = single(rows, strategy_of(rows.first || {}))

        # @param row [Hash] a search row
        # @return [String] the search whose score column the row carries:
        #   'vector' or 'fulltext'; 'recent' for a row with neither (chosen by time)
        #
        def strategy_of(row) = SINGLE_SCORES.find { |_name, (column, _)| row.key?(column) }&.first || 'recent'

        # @param rows [Array<Hash>] hybrid search rows (see HybridSearch::RrfRows.normalize)
        # @param sources [Hash{Symbol => HybridSearch::RrfSql::Source}] the searches hybrid search fuses
        # @return [Array<Hash>] copies of the rows, each with 'explain'
        #
        def hybrid(rows, sources: HybridSearch::RrfSql::SOURCES)
          rows.map { |row| row.merge('explain' => build('hybrid', hybrid_searches(row, sources), row['rrf_score'])) }
        end

        # @param rows [Array<Hash>] the rows of one search, best first
        # @param strategy [String, Symbol] 'vector' or 'fulltext'; anything else
        #   is no search (rows chosen by time), explained with no searches
        # @return [Array<Hash>] copies of the rows, each with 'explain'
        #
        def single(rows, strategy, offset = 0)
          name = strategy.to_s
          rows.each.with_index(offset + 1).map { |row, rank| row.merge('explain' => build(name, single_search(row, name, rank))) }
        end

        # Record a stage that scored the rows again after the search
        #
        # @param rows [Array<Hash>] rows, explained or not
        # @param stage [String] name of the stage
        # @param score_key [String] the row column holding the stage's score
        # @return [Array<Hash>] the rows, the explained ones copied with the
        #   stage appended to their adjustments
        #
        def adjusted(rows, stage, score_key)
          rows.map do |row|
            explain = row['explain'] if row.key?(score_key)
            next row unless explain

            adjustment = { 'stage' => stage, 'score' => row[score_key] }
            row.merge('explain' => explain.merge('adjustments' => [*explain['adjustments'], adjustment]))
          end
        end

        # @param strategy [String] the search that ran
        # @param searches [Hash{String => Hash}] the entry of each search that found the node
        # @param rrf_score [Float, nil] the fused score, for hybrid search
        # @return [Hash] the 'explain' hash, with no adjustments yet
        #
        def build(strategy, searches, rrf_score = nil)
          { 'strategy' => strategy, 'searches' => searches, 'rrf_score' => rrf_score, 'adjustments' => [] }
        end

        # @param row [Hash] hybrid search row
        # @param sources [Hash{Symbol => HybridSearch::RrfSql::Source}]
        # @return [Hash{String => Hash}] source name => its entry, for the sources that ranked the row
        #
        def hybrid_searches(row, sources)
          sources.filter_map { |name, source| [name.to_s, hybrid_search(row, source)] if row[source.rank_key] }.to_h
        end

        # @param row [Hash] hybrid search row the source ranked
        # @param source [HybridSearch::RrfSql::Source]
        # @return [Hash] 'rank', 'score', 'score_name', the score's list if it has one, 'rrf_term'
        #
        def hybrid_search(row, source)
          rank = row[source.rank_key].to_i
          { 'rank' => rank, **raw_score(row[source.ranked_column], source), 'rrf_term' => 1.0 / (HybridSearch::RRF_K + rank) }
        end

        # @param value [Numeric, Array, nil] what the source's ranked CTE carries for the row
        # @param source [HybridSearch::RrfSql::Source]
        # @return [Hash] 'score' and 'score_name'; a list scores as its size and is kept under its column name
        #
        def raw_score(value, source)
          score_name = source.order
          return { 'score' => value, 'score_name' => score_name } unless value.is_a?(Array)

          { 'score' => value.size, 'score_name' => score_name, source.ranked_column => value }
        end

        # @param row [Hash] a row of the search
        # @param strategy [String] 'vector' or 'fulltext'
        # @param rank [Integer] the row's 1-based position in the search's results
        # @return [Hash{String => Hash}] the one search's entry; {} for a strategy that is no search
        #
        def single_search(row, strategy, rank)
          column, score_name = SINGLE_SCORES[strategy]
          return {} unless column

          { strategy => { 'rank' => rank, 'score' => row[column]&.to_f, 'score_name' => score_name } }
        end
      end
    end
  end
end
