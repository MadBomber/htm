# frozen_string_literal: true

class HTM
  class LongTermMemory
    # Full-text search using PostgreSQL tsvector and pg_trgm
    #
    # Performs keyword-based search using:
    # - PostgreSQL full-text search (tsvector/tsquery) for stemmed word matching
    # - Trigram fuzzy matching (pg_trgm) for typos and partial words
    # - Combined scoring: tsvector matches rank higher, trigram provides fallback
    #
    # Results are cached for performance.
    #
    # Security: All queries use parameterized placeholders to prevent SQL injection.
    #
    module FulltextSearch
      # Maximum results to prevent DoS via unbounded queries
      MAX_FULLTEXT_LIMIT = 1000

      # Score boost for tsvector matches over trigram matches
      # Ensures exact word matches rank above fuzzy matches
      TSVECTOR_SCORE_BOOST = 1.0

      # Full-text search
      #
      # @param query [String] Search query
      # @param limit [Integer] Maximum results (capped at MAX_FULLTEXT_LIMIT)
      # @param filters [HTM::SearchFilters] timeframe, metadata, time axis and as_of
      # @param explain [Boolean, nil] true adds 'explain' to each node: its rank and text
      #   score in this search (see SearchExplanation)
      # @return [Array<Hash>] Matching nodes; each is recorded as accessed, cached result or not
      #
      def search_fulltext(query:, limit:, filters: HTM::SearchFilters.none, explain: nil, offset: 0)
        # Enforce limit to prevent DoS
        safe_limit = limit.to_i.clamp(1, MAX_FULLTEXT_LIMIT)

        rows = HTM::Telemetry.measure(HTM::Telemetry.search_latency, 'strategy' => 'fulltext') do
          @cache.fetch(:fulltext, query, safe_limit, offset, *filters.cache_key) do
            search_fulltext_uncached(query:, limit: safe_limit, filters:, offset:)
          end
        end
        accessed(SearchExplanation.for(explain).single(rows, :fulltext, offset))
      end

      # The score of a word match. Hits rank above fuzzy matches, whose score is at most 1.
      #
      # @param query_literal [String] SQL-escaped query string
      # @param content [String] the content column
      # @return [String] SQL expression
      #
      def self.text_rank_sql(query_literal, content = 'content')
        "(#{TSVECTOR_SCORE_BOOST} + ts_rank(to_tsvector('english', #{content}), plainto_tsquery('english', #{query_literal})))"
      end

      private

      # Uncached full-text search combining tsvector and trigram matching
      #
      # Uses UNION to combine:
      # 1. tsvector matches (stemmed words, high priority)
      # 2. trigram matches (fuzzy/partial, lower priority fallback)
      #
      # A node both find is only in the first. Access is recorded by
      # the public searches, for the rows they return.
      #
      # @param query [String] Search query
      # @param limit [Integer] Maximum results
      # @param filters [HTM::SearchFilters] Search filters
      # @param offset [Integer] Results to skip
      # @return [Array<Hash>] Matching nodes
      #
      def search_fulltext_uncached(query:, limit:, filters: HTM::SearchFilters.none, offset: 0)
        page = RankedPage.for(filters:, order: %w[rank id], scores: %w[rank match_type], limit:, offset:)
        page.rows do |count, skipped|
          HTM.db.fetch("#{fulltext_sql(query_literal: sql_text(query), limit: count + skipped, page:)} OFFSET #{skipped.to_i}")
        end
      end

      # @param text [String]
      # @return [String] it as a quoted SQL literal
      #
      def sql_text(text) = HTM.db.literal(text)

      # tsvector matches get a boosted score, trigram matches are the fuzzy
      # fallback below them. Values are escaped literals, not ? placeholders:
      # a ? in a filter's own value would be taken for one.
      #
      # @param query_literal [String] SQL-escaped query string
      # @param limit [Integer] Maximum results, and most fuzzy matches among them. A larger one only
      #   adds fuzzy matches below those of a smaller one, on which DocumentPage relies
      # @param page [RankedPage] Whose filters apply. A page of documents is given every word match
      #   (DocumentPage#kept), and fuzzy ones when those are of too few documents (DocumentPage#short_sql)
      # @return [String] Complete SQL query
      #
      def fulltext_sql(query_literal:, limit:, page:)
        additional_sql = page.filters.and_sql
        <<~SQL
          WITH tsvector_matches AS (
            -- Primary: tsvector full-text search (stemmed word matching)
            SELECT id, #{FulltextSearch.text_rank_sql(query_literal)} as text_rank#{page.document_column}
            FROM nodes
            WHERE deleted_at IS NULL
            AND to_tsvector('english', content) @@ plainto_tsquery('english', #{query_literal})
            #{additional_sql}
          ),
          -- Fallback: trigram fuzzy matching (typos, partial words)
          #{TrigramSql.cte(query_literal:, limit:, additional_sql:, short: page.short_sql('tsvector_matches', limit))},
          combined AS (
            SELECT id, text_rank, 'tsvector' as match_type FROM tsvector_matches
            UNION ALL
            (SELECT id, text_rank, 'trigram' as match_type FROM trigram_matches
            ORDER BY text_rank DESC, id DESC
            LIMIT #{limit}) -- the CTE can hold more: every long memory that is similar enough
            ORDER BY text_rank DESC, id DESC
            LIMIT #{page.kept(limit)}
          )
          SELECT n.id, n.content, n.access_count, n.restated_count, n.created_at, n.occurred_at, n.token_count,
                 combined.text_rank as rank, combined.match_type
          FROM combined
          JOIN nodes n ON n.id = combined.id
          ORDER BY combined.text_rank DESC, n.id DESC
        SQL
      end
    end
  end
end
