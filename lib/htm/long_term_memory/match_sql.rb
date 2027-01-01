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

        ["worded AS MATERIALIZED (SELECT n.id FROM nodes n WHERE n.deleted_at IS NULL AND #{HTM::Namespace.sql('n')} AND #{words_held})"]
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
         "#{name} AS MATERIALIZED (#{numbered(selects.join(' UNION '), filters.distinct)})"]
      end

      # @return [String] SQL condition: the node holds all the words
      def words_held = "to_tsvector('english', n.content) @@ plainto_tsquery('english', #{words})"

      # @param node_id [String] the id column
      # @return [Array<String>] SQL conditions: the node mentions an entity the query names
      def mentions(node_id = 'n.id') = HTM::EntityScope.new(groups: [entity_ids], types: []).conditions(node_id)

      # @param filters [HTM::SearchFilters]
      # @param conditions [Array<String>]
      # @param extra [String] more columns (", expression AS name")
      # @return [String] SELECT of the active nodes that pass the filters and the conditions
      def found(filters, *conditions, extra: '')
        "SELECT #{columns(filters)}#{extra} FROM nodes n WHERE #{active(filters, *conditions)}"
      end

      private

      # @param filters [HTM::SearchFilters]
      # @param conditions [Array<String>]
      # @return [String] SQL condition: an active node that passes the filters and the conditions
      def active(filters, *conditions) = ['n.deleted_at IS NULL', *filters.conditions(table_alias: 'n'), *conditions].join(' AND ')

      # @param matches [String] SELECT of a table of matches
      # @param distinct [HTM::DocumentKey, nil]
      # @return [String] it, with the documents numbered when they are what is counted
      def numbered(matches, distinct)
        return matches unless distinct

        "SELECT found.*, dense_rank() OVER (ORDER BY #{distinct.text_sql('n')}) AS unit " \
          "FROM (#{matches}) found JOIN nodes n ON n.id = found.id"
      end

      # @param filters [HTM::SearchFilters]
      # @return [String] the columns of a table of matches
      def columns(filters)
        return 'n.id, n.created_at AS starts_at, n.created_at AS ends_at' if filters.time_axis == :recorded

        'n.id, n.occurred_at AS starts_at, COALESCE(n.occurred_until, n.occurred_at) AS ends_at'
      end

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
      # @return [String] SELECT of the nodes nearest to the query, with their
      #   distance: all there are, up to one more than CAP
      def scan(filters)
        HTM::NearestSql.new(from: 'nodes n', where: active(filters, 'n.embedding IS NOT NULL'), columns: columns(filters),
                            distance: "n.embedding <=> #{vector}::sparsevec", limit: CAP + 1).to_sql
      end

      # Whether matches may be missing: every node seen is close enough, and
      # there are others, because more than CAP are close enough.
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
