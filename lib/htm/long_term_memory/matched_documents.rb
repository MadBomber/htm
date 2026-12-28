# frozen_string_literal: true

class HTM
  class LongTermMemory
    # The documents among the matches of a search with filters.distinct, best
    # first: by the best node of each, in the order recall gives them. Several
    # searches are fused as hybrid search does it (see HybridSearch), but over
    # every match, not over the candidates.
    #
    # @!attribute match [MatchSql]
    # @!attribute filters [HTM::SearchFilters] with distinct
    # @!attribute table [String] name of the table of matches (see MatchSql#ctes)
    MatchedDocuments = Data.define(:match, :filters, :table) do
      # @param limit [Integer] most documents listed
      # @return [String] SELECT of value (a JSON list of the values that tell them apart) and count
      def to_sql(limit:)
        best_first = 'score DESC, id DESC'
        <<~SQL
          SELECT json_agg(#{filters.distinct.value_sql('n')} ORDER BY score DESC, best.id DESC)::text AS value, count(*) AS count
          FROM (
            SELECT * FROM (
              SELECT DISTINCT ON (unit) id, score
              FROM #{table} JOIN (
                SELECT id, sum(1.0 / (#{HybridSearch::RRF_K} + rank)) AS score FROM (#{ranks.join(' UNION ALL ')}) ranks GROUP BY id
              ) scores USING (id)
              ORDER BY unit, #{best_first}
            ) documents
            ORDER BY #{best_first} LIMIT #{limit}
          ) best JOIN nodes n ON n.id = best.id
        SQL
      end

      # @return [Array<String>] one SELECT of id and rank for each search that
      #   ranks the matches; the latest first when none does
      def ranks
        found = [words, vector, entities].compact
        found.empty? ? [ranked('m.starts_at DESC', "#{table} m")] : found
      end

      # The texts are scored in a scan of their own, as recall does it, and not
      # joined to the table of matches: PostgreSQL then does it in parallel.
      #
      # @return [String, nil] ranks by how well the text matches; nil when no words are searched for
      def words
        literal = match.words or return
        score   = FulltextSearch.text_rank_sql(literal, 'n.content')
        ranked('m.text_rank DESC', "(#{match.found(filters, match.words_held, extra: ", #{score} AS text_rank")}) m")
      end

      # @return [String, nil] ranks by closeness; nil without a vector search
      def vector = (ranked('1 - s.distance DESC', "#{table} m JOIN #{table}_seen s USING (id)") if match.vector)

      # @return [String, nil] the same rank for all that mention an entity the
      #   query names; nil when it names none
      def entities
        return unless match.entity_ids&.any?

        "SELECT m.id, 1 AS rank FROM #{table} m WHERE #{match.mentions('m.id').join(' AND ')}"
      end

      # @param order [String] SQL, best first
      # @param from [String] SQL FROM clause, the nodes as m
      # @return [String] SELECT of id and its rank in that order
      def ranked(order, from) = "SELECT m.id, row_number() OVER (ORDER BY #{order}, m.id DESC) AS rank FROM #{from}"
    end
  end
end
