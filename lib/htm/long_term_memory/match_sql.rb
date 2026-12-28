# frozen_string_literal: true

class HTM
  class LongTermMemory
    # The SQL for every node a search matches, not just its best ones
    #
    # Ranked searches keep the best rows and need no edge between a match and
    # the rest. To count matches there has to be one:
    #
    # - words: the nodes holding all the words, stemmed. The fuzzy matches
    #   full-text recall adds below them are similar, not matches
    # - vector: the nodes at least min_similarity close to the query, at most CAP of them
    # - entities: the nodes mentioning an entity the query names
    #
    # Several are joined by OR. Without any, every node that passes the
    # filters matches.
    #
    # @!attribute words [String, nil] the query, as an SQL literal
    # @!attribute vector [String, nil] the query's embedding, as an SQL literal
    # @!attribute min_similarity [Float]
    # @!attribute entity_ids [Array<Integer>, nil] the entities the query names, with everything merged into them
    # @!attribute unfound [Boolean] true for a query no search could take up: nothing matches
    MatchSql = Data.define(:words, :vector, :min_similarity, :entity_ids, :unfound)

    # (documented above)
    class MatchSql
      # Most nodes a vector search matches
      CAP = 1000

      # @param parts [Hash] min_similarity: and unfound:
      def initialize(words: nil, vector: nil, entity_ids: nil, **parts) = super

      # The CTEs every table of matches reads
      #
      # The words are looked up in their index alone. In one WHERE clause with
      # the filters PostgreSQL would check them against the text of each
      # candidate again, and parsing a text takes far longer than all the rest.
      #
      # @return [Array<String>]
      def shared_ctes
        return [] unless words

        held = "to_tsvector('english', n.content) @@ plainto_tsquery('english', #{words})"
        ["worded AS MATERIALIZED (SELECT n.id FROM nodes n WHERE n.deleted_at IS NULL AND #{HTM::Namespace.sql('n')} AND #{held})"]
      end

      # CTEs giving one table of matches: id, starts_at and ends_at (its time on the filters' axis),
      # and with filters.distinct unit, a number each document has for itself
      #
      # @param name [String] name of the table; "<name>_nearest" holds the vector
      #   matches, and "<name>_capped" whether there may be more of them
      # @param filters [HTM::SearchFilters]
      # @return [Array<String>]
      def ctes(name, filters)
        nearest = "#{name}_nearest"
        selects = [
          (found(filters, 'n.id IN (SELECT id FROM worded)') if words),
          ("SELECT * FROM #{nearest}" if vector),
          (found(filters, *mentions) if entity_ids&.any?)
        ].compact
        selects = [found(filters, *('FALSE' if unfound))] if selects.empty?

        [*(nearest_ctes(name, filters) if vector),
         "#{name} AS MATERIALIZED (#{numbered(selects.join(' UNION '), filters)})"]
      end

      # The documents among the matches, best first: by the best node of each,
      # in the order recall gives them. Several searches are fused as hybrid
      # search does it (see HybridSearch), here over every match.
      #
      # @param name [String] name of a table of matches
      # @param filters [HTM::SearchFilters] its filters, with distinct
      # @param limit [Integer] most documents listed
      # @return [String] SELECT of value (a JSON list of the values that tell them apart) and count
      def documents_select(name, filters, limit:)
        best_first = 'score DESC, id DESC'
        <<~SQL
          SELECT json_agg(#{filters.document_value('n')} ORDER BY score DESC, best.id DESC)::text AS value, count(*) AS count
          FROM (
            SELECT * FROM (
              SELECT DISTINCT ON (unit) id, score
              FROM #{name} JOIN (
                SELECT id, sum(1.0 / (#{HybridSearch::RRF_K} + rank)) AS score FROM (#{ranks(name).join(' UNION ALL ')}) ranks GROUP BY id
              ) scores USING (id)
              ORDER BY unit, #{best_first}
            ) documents
            ORDER BY #{best_first} LIMIT #{limit}
          ) best JOIN nodes n ON n.id = best.id
        SQL
      end

      private

      # @param matches [String] SELECT of a table of matches
      # @param filters [HTM::SearchFilters]
      # @return [String] it, with the documents numbered when they are what is counted
      def numbered(matches, filters)
        return matches unless filters.distinct

        "SELECT found.*, dense_rank() OVER (ORDER BY #{filters.document_sql(table_alias: 'n')}) AS unit " \
          "FROM (#{matches}) found JOIN nodes n ON n.id = found.id"
      end

      # @param name [String] name of a table of matches
      # @return [Array<String>] SELECTs of id and rank, one for each search that
      #   ranks the matches; the latest first when none does. All that mention
      #   an entity rank the same.
      def ranks(name)
        found = [
          (ranked("#{FulltextSearch.text_rank_sql(words, 'n.content')} DESC", "#{name} m JOIN worded USING (id) JOIN nodes n USING (id)") if words),
          (ranked('1 - s.distance DESC', "#{name} m JOIN #{name}_seen s USING (id)") if vector),
          ("SELECT m.id, 1 AS rank FROM #{name} m WHERE #{mentions('m.id').join(' AND ')}" if entity_ids&.any?)
        ].compact
        found.empty? ? [ranked('m.starts_at DESC', "#{name} m")] : found
      end

      # @param order [String] SQL, best first
      # @param from [String] SQL FROM clause, the table of matches as m
      # @return [String] SELECT of id and its rank in that order
      def ranked(order, from) = "SELECT m.id, row_number() OVER (ORDER BY #{order}, m.id DESC) AS rank FROM #{from}"

      # @param filters [HTM::SearchFilters]
      # @return [String] the columns of a table of matches
      def columns(filters)
        return 'n.id, n.created_at AS starts_at, n.created_at AS ends_at' if filters.time_axis == :recorded

        'n.id, n.occurred_at AS starts_at, COALESCE(n.occurred_until, n.occurred_at) AS ends_at'
      end

      # @param filters [HTM::SearchFilters]
      # @param conditions [Array<String>]
      # @return [String] SELECT of the active nodes that pass the filters and the conditions
      def found(filters, *conditions)
        where = ['n.deleted_at IS NULL', *filters.conditions(table_alias: 'n'), *conditions]
        "SELECT #{columns(filters)} FROM nodes n WHERE #{where.join(' AND ')}"
      end

      # @param node_id [String] the id column
      # @return [Array<String>] SQL conditions: the node mentions an entity the query names
      def mentions(node_id = 'n.id') = HTM::EntityScope.new(groups: [entity_ids], types: []).conditions(node_id)

      # The floor is applied to the nearest nodes, one more than CAP, so the
      # vector index can find them (see VectorSearch)
      #
      # @param name [String]
      # @param filters [HTM::SearchFilters]
      # @return [Array<String>]
      def nearest_ctes(name, filters)
        seen   = "#{name}_seen"
        within = "distance <= #{1 - min_similarity.to_f}"
        ["#{seen} AS MATERIALIZED (#{scan(filters)})",
         "#{name}_nearest AS MATERIALIZED (SELECT id, starts_at, ends_at FROM #{seen} WHERE #{within} ORDER BY distance LIMIT #{CAP})",
         "#{name}_capped AS MATERIALIZED (#{capped_select(seen, within, embedded(filters))})"]
      end

      # @param filters [HTM::SearchFilters]
      # @return [String] SELECT of the nodes a vector search can find
      def embedded(filters) = found(filters, 'n.embedding IS NOT NULL')

      # @param filters [HTM::SearchFilters]
      # @return [String] SELECT of the nodes nearest to the query, with their distance. An index
      #   scan can give up before the limit.
      def scan(filters)
        distance = "n.embedding <=> #{vector}::sparsevec"
        rows     = embedded(filters).sub(' FROM nodes', ", #{distance} AS distance FROM nodes")
        "#{rows} ORDER BY #{distance} LIMIT #{CAP + 1}"
      end

      # Whether matches may be missing: every node seen is close enough, and
      # there are others. Either more than CAP are close enough, or the scan
      # gave up before it came to one that is not.
      #
      # @param seen [String] name of the table of nodes scanned, with their distance
      # @param within [String] SQL condition: a node is close enough
      # @param all [String] SELECT of the nodes that could have been scanned
      # @return [String] SELECT of one Boolean, capped
      def capped_select(seen, within, all)
        "SELECT NOT EXISTS (SELECT 1 FROM #{seen} WHERE NOT (#{within})) " \
          "AND (SELECT least(count(*), #{CAP}) FROM #{seen}) < (SELECT count(*) FROM (#{all} LIMIT #{CAP + 1}) others) AS capped"
      end
    end
  end
end
