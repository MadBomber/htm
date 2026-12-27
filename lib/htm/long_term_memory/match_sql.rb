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

      # CTEs giving one table of matches: id, starts_at and ends_at (its time on the filters' axis)
      #
      # @param name [String] name of the table; "<name>_nearest" holds the vector matches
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

        [*("#{nearest} AS MATERIALIZED (#{nearest_select(filters)})" if vector),
         "#{name} AS MATERIALIZED (#{selects.join(' UNION ')})"]
      end

      private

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

      # @return [Array<String>]
      def mentions = HTM::EntityScope.new(groups: [entity_ids], types: []).conditions('n.id')

      # The floor is applied to the nearest CAP nodes, so the vector index can
      # find them (see VectorSearch)
      #
      # @param filters [HTM::SearchFilters]
      # @return [String]
      def nearest_select(filters)
        distance = "n.embedding <=> #{vector}::sparsevec"
        rows = found(filters, 'n.embedding IS NOT NULL').sub(' FROM nodes', ", #{distance} AS distance FROM nodes")
        "SELECT id, starts_at, ends_at FROM (#{rows} ORDER BY #{distance} LIMIT #{CAP}) near " \
          "WHERE distance <= #{1 - min_similarity.to_f}"
      end
    end
  end
end
