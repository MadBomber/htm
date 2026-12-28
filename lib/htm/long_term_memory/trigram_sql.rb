# frozen_string_literal: true

class HTM
  class LongTermMemory
    # The SQL of the fuzzy (pg_trgm) match shared by full-text and hybrid search
    #
    # It finds the memories most similar to the query, best first, that the
    # tsvector search did not find. The index idx_nodes_content_trgm_gist
    # hands them over nearest first, so only about as many as the limit are
    # compared with the query, not every memory.
    #
    # The threshold is applied after the limit. The rows are in order of
    # similarity, so this keeps the same rows as applying it first, and a
    # condition on similarity() inside would make the scan go on to the end of
    # the index whenever fewer rows than the limit reach the threshold. It also
    # needs no pg_trgm.similarity_threshold, which the % operator reads from the
    # session. Equal similarities come newest first, by id, so which of
    # them the limit keeps is the same on every run.
    #
    # <-> is 1 - similarity(), so ordering by either is the same.
    module TrigramSql
      # Lowest similarity a match may have (0.0-1.0): lower finds more, stricter when higher
      SIMILARITY_THRESHOLD = 0.1

      # Longest content (characters) in idx_nodes_content_trgm_gist; the longer
      # memories are in idx_nodes_long_content. Changing it takes a migration.
      INDEXED_LENGTH = 2000

      # Rows further than this from the query are dropped before their
      # similarity is computed. A little above 1 - SIMILARITY_THRESHOLD: the
      # exact comparison is on the similarity itself, not on the rounded distance.
      DISTANCE_CUTOFF = 1 - SIMILARITY_THRESHOLD + 0.001

      class << self
        # The trigram_matches CTE: id and text_rank (the similarity) of at
        # least the +limit+ best matches, unordered. It reads the ids of a CTE
        # named tsvector_matches, leaves those out, and is empty when they
        # are enough for the caller, since they rank above any fuzzy match.
        #
        # @param query_literal [String] SQL-escaped query string
        # @param limit [Integer] how many of the best matches the caller keeps
        # @param additional_sql [String] extra WHERE conditions ("AND ...", no table alias);
        #   HTM::SearchFilters#and_sql, which holds the one on the namespace
        # @param short [String] SQL condition: the tsvector matches are not enough; by default,
        #   that they do not fill the limit
        # @return [String]
        #
        def cte(query_literal:, limit:, additional_sql:, short: "(SELECT count(*) FROM tsvector_matches) < #{limit}")
          parts = { query_literal:, short:, additional_sql: }
          <<~SQL.chomp
            trigram_matches AS (
              SELECT id, text_rank
              FROM (
                SELECT id, similarity(content, #{query_literal}) as text_rank
                FROM (
                  (#{candidates("<= #{INDEXED_LENGTH}", **parts)}
                  ORDER BY content <-> #{query_literal}, id DESC
                  LIMIT #{limit})
                  UNION ALL
                  (#{candidates("> #{INDEXED_LENGTH}", **parts)})
                ) nearest
                WHERE distance <= #{DISTANCE_CUTOFF}
                OFFSET 0 -- computes each similarity once
              ) scored
              WHERE text_rank >= #{SIMILARITY_THRESHOLD}
            )
          SQL
        end

        private

        # @param length_condition [String] comparison of the content's length
        # @return [String] SELECT of the nodes the fuzzy match looks at, with their distance
        #
        def candidates(length_condition, query_literal:, short:, additional_sql:)
          <<~SQL.chomp
            SELECT id, content, content <-> #{query_literal} as distance
            FROM nodes
            WHERE deleted_at IS NULL
            AND char_length(content) #{length_condition}
            AND #{short}
            AND id <> ALL (ARRAY(SELECT id FROM tsvector_matches))
            #{additional_sql}
          SQL
        end
      end
    end
  end
end
