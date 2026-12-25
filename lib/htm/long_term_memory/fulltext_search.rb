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

      # Minimum trigram similarity threshold (0.0-1.0)
      # Lower = more fuzzy matches, higher = stricter matching
      TRIGRAM_SIMILARITY_THRESHOLD = 0.1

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
      def search_fulltext(query:, limit:, filters: HTM::SearchFilters.none, explain: nil)
        # Enforce limit to prevent DoS
        safe_limit = limit.to_i.clamp(1, MAX_FULLTEXT_LIMIT)

        rows = HTM::Telemetry.measure(HTM::Telemetry.search_latency, 'strategy' => 'fulltext') do
          @cache.fetch(:fulltext, query, safe_limit, *filters.cache_key) do
            search_fulltext_uncached(query:, limit: safe_limit, filters:)
          end
        end
        accessed(SearchExplanation.for(explain).single(rows, :fulltext))
      end

      private

      # Uncached full-text search combining tsvector and trigram matching
      #
      # Uses UNION to combine:
      # 1. tsvector matches (stemmed words, high priority)
      # 2. trigram matches (fuzzy/partial, lower priority fallback)
      #
      # Deduplicates by taking highest score per node. Access is recorded by
      # the public searches, for the rows they return.
      #
      # @param query [String] Search query
      # @param limit [Integer] Maximum results
      # @param filters [HTM::SearchFilters] Search filters
      # @return [Array<Hash>] Matching nodes
      #
      def search_fulltext_uncached(query:, limit:, filters: HTM::SearchFilters.none)
        # An argument, not part of the statement: a "?" in a filter's value is not a placeholder
        additional_sql = Sequel.lit(filters.and_sql)

        # Combined tsvector + trigram search
        # tsvector matches get boosted score, trigram provides fuzzy fallback
        # Note: Using ? placeholders for Sequel compatibility
        sql = <<~SQL
          WITH tsvector_matches AS (
            -- Primary: tsvector full-text search (stemmed word matching)
            SELECT id, content, access_count, restated_count, created_at, occurred_at, token_count,
                   (? + ts_rank(to_tsvector('english', content), plainto_tsquery('english', ?))) as score,
                   'tsvector' as match_type
            FROM nodes
            WHERE deleted_at IS NULL
            AND to_tsvector('english', content) @@ plainto_tsquery('english', ?)
            ?
          ),
          trigram_matches AS (
            -- Fallback: trigram fuzzy matching (typos, partial words). It compares every
            -- node, and ranks below any tsvector match, so it is skipped when those fill the limit
            SELECT id, content, access_count, restated_count, created_at, occurred_at, token_count,
                   similarity(content, ?) as score,
                   'trigram' as match_type
            FROM nodes
            WHERE deleted_at IS NULL
            AND (SELECT count(*) FROM tsvector_matches) < ?
            AND similarity(content, ?) >= ?
            AND id NOT IN (SELECT id FROM tsvector_matches)
            ?
          ),
          combined AS (
            SELECT * FROM tsvector_matches
            UNION ALL
            SELECT * FROM trigram_matches
          )
          SELECT id, content, access_count, restated_count, created_at, occurred_at, token_count,
                 MAX(score) as rank, match_type
          FROM combined
          GROUP BY id, content, access_count, restated_count, created_at, occurred_at, token_count, match_type
          ORDER BY rank DESC
          LIMIT ?
        SQL

        rows = HTM.db.fetch(
          sql,
          TSVECTOR_SCORE_BOOST,           # boost for tsvector
          query,                           # query for ts_rank
          query,                           # query for plainto_tsquery
          additional_sql,
          query,                           # query for similarity (trigram)
          limit,                           # tsvector matches that make trigram unnecessary
          query,                           # query for similarity condition
          TRIGRAM_SIMILARITY_THRESHOLD,    # similarity threshold
          additional_sql,
          limit                            # limit
        ).all

        rows.map { it.transform_keys(&:to_s) }
      end
    end
  end
end
