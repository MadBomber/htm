# frozen_string_literal: true

require 'json'

class HTM
  class LongTermMemory
    # What to match: a query, how to search for it, and the filters
    #
    # @!attribute query [String, nil] nil or blank: the filters alone decide
    # @!attribute strategy [Symbol] :fulltext, :vector or :hybrid
    # @!attribute sources [Array<Symbol>, nil] the searches of hybrid to use (nil: all but search.disabled_sources)
    # @!attribute min_similarity [Float] cosine similarity a vector match needs
    # @!attribute filters [HTM::SearchFilters]
    Matching = Data.define(:query, :strategy, :sources, :min_similarity, :filters)

    # (documented above)
    class Matching
      # Cosine similarity a vector match needs when the caller does not say:
      # what two memories need to be linked as neighbors (relationships.min_similarity)
      DEFAULT_MIN_SIMILARITY = 0.7

      # The searches that can tell a match, by strategy. Hybrid search also
      # ranks by tags and relationships, but sharing a broad tag with the query
      # does not make a node a match, so they add none (and no model is asked for tags).
      SEARCHES = { fulltext: %i[fulltext], vector: %i[vector], hybrid: %i[fulltext vector entities] }.freeze

      # @param options [Hash] the members; each has a default
      def initialize(query: nil, strategy: :fulltext, sources: nil, min_similarity: DEFAULT_MIN_SIMILARITY, filters: HTM::SearchFilters.none)
        super
      end

      # @return [Boolean] true when there is a query to search for
      def query? = !query.to_s.strip.empty?

      # @return [Array<Symbol>] the searches to run; none without a query
      def searches
        return [] unless query?

        found = SEARCHES.fetch(strategy)
        return found unless strategy == :hybrid

        sources ? found & sources : found - HTM.config.search_disabled_sources
      end

      # @return [Array] values identifying it in a cache key
      def cache_key
        embedded = searches.include?(:vector) ? [min_similarity.to_f, *HTM::EmbeddingProfile.query_key] : []
        [query, searches, *embedded, *filters.cache_key, filters.entity_scope.asked]
      end

      # @param embedding_service [Object, nil] embeds the query, for a vector match
      # @return [MatchSql]
      # @param embedding_service [Object, nil] embeds the query, for a vector match
      # @param counting [Hash] facets:, except: and ids:, as FacetSearch#count_facets takes them
      # @return [Statement] the statement that counts these matches
      def statement(embedding_service, **counting) = FacetSearch::Statement.new(match: to_sql(embedding_service), filters:, **counting)

      def to_sql(embedding_service)
        used = searches
        MatchSql.new(min_similarity:, unfound: query?,
                     words: (HTM.db.literal(query) if used.include?(:fulltext)),
                     vector: (embedding_literal(embedding_service) if used.include?(:vector)),
                     entity_ids: (HTM::EntityLookup.named_in(query).flat_map(&:family_ids) if used.include?(:entities)))
      end

      # @param embedding_service [Object]
      # @return [String, nil] the query's embedding as an SQL literal; nil when the service gave none
      def embedding_literal(embedding_service)
        embedding = Array(HTM::EmbeddingProfile.embed_query(embedding_service, query))
        return HTM.db.literal(HTM::SqlBuilder.sanitize_embedding(embedding)) unless embedding.empty?

        HTM.logger.error("Invalid embedding returned from embedding service")
        nil
      end
    end

    # Totals and counts per value over everything a search matches
    #
    # recall answers with its best rows; this says how many there are in all,
    # and how they spread over tags, metadata values, entities and time. One
    # SQL statement answers everything asked at once.
    #
    # Nothing is written and no model reads the query. Only a vector match
    # needs the query's embedding.
    module FacetSearch
      # Most ids listed
      MAX_IDS = 1000

      # Count what a search matches
      #
      # @param matching [Matching]
      # @param facets [Array<Facets::Tags, Facets::Metadata, Facets::EntityType, Facets::Entities, Facets::Period>]
      # @param except [Array<Symbol>] names of the facets counted as if the filter on the same thing were off
      # @param ids [Boolean, nil] list the ids of the matches too, or with
      #   filters.distinct the documents
      # @param embedding_service [Object, nil] embeds the query, for a vector match
      # @return [Hash] see HTM#facets
      def count_facets(matching, facets: [], except: [], ids: nil, embedding_service: HTM)
        rows = HTM::Telemetry.measure(HTM::Telemetry.search_latency, 'strategy' => 'facets') do
          @cache.fetch(*facets_key(matching, facets, except, ids)) do
            HTM.db.fetch(matching.statement(embedding_service, facets:, except:, ids:).to_sql).all
          end
        end
        Answer.new(facets:, rows:).to_h
      end

      # The cache key of a count: the facets, what they leave out and the search
      def facets_key(matching, facets, except, ids) = [:facets, facets.map(&:cache_key), except, ids == true, *matching.cache_key]

      # The one statement: rows of part, value and count. part is the
      # position of a facet, or one of the names in PARTS.
      Statement = Data.define(:match, :filters, :facets, :except, :ids) do
        # @return [String]
        def to_sql
          ctes = match.shared_ctes + tables.flat_map { |scope, name| match.ctes(name, scope) }
          "WITH #{ctes.join(",\n")}\n#{selects.join("\nUNION ALL\n")}"
        end

        # The tables of matches: one for the search itself, first, and one for
        # each different set of filters a facet is counted over
        #
        # @return [Hash{HTM::SearchFilters => String}] filters => table name
        def tables
          scopes = [filters, *facets.map { it.counted_over(filters_of(it)) }].uniq
          scopes.each_with_index.to_h { |scope, index| [scope, "matches_#{index}"] }
        end

        # @param facet [Object] one of facets
        # @return [HTM::SearchFilters]
        def filters_of(facet) = except.include?(facet.name) ? facet.relax(filters) : filters

        # @return [Array<String>]
        def selects
          names  = tables
          counts = facets.each_with_index.flat_map do |facet, index|
            scope = filters_of(facet)
            table = names.fetch(facet.counted_over(scope))
            [part(index, facet.sql(table, scope)), *capped_part(index, table)]
          end
          [total_part, *capped_part('total', 'matches_0'), *ids_part, *counts]
        end

        # @return [String] how many nodes match, or with filters.distinct documents
        def total_part
          part('total', "SELECT NULL AS value, #{filters.distinct ? 'count(DISTINCT unit)' : 'count(*)'} AS count FROM matches_0")
        end

        # @param name [String, Integer] of the part counted over the table
        # @param table [String]
        # @return [String, nil] a count of 1 when the vector search left matches out of the table
        def capped_part(name, table)
          part("capped_#{name}", "SELECT NULL AS value, capped::integer AS count FROM #{table}_capped") if match.vector
        end

        # @return [String, nil] the ids, latest first, or the documents, best first, as one JSON list
        def ids_part
          return unless ids
          return part('ids', MatchedDocuments.new(match:, filters:, table: 'matches_0').to_sql(limit: MAX_IDS)) if filters.distinct

          latest = "SELECT id, starts_at FROM matches_0 ORDER BY starts_at DESC, id DESC LIMIT #{MAX_IDS}"
          part('ids', "SELECT json_agg(id ORDER BY starts_at DESC, id DESC)::text AS value, count(*) AS count FROM (#{latest}) latest")
        end

        # @param name [String, Integer]
        # @param sql [String] SELECT of value and count
        # @return [String]
        def part(name, sql) = "SELECT '#{name}' AS part, value::text AS value, count FROM (#{sql}) part_#{name}"
      end

      # Turns the rows of a Statement into what the caller reads
      Answer = Data.define(:facets, :rows) do
        # @return [Hash] total:, total_is:, capped:, ids: (when asked for) and each facet
        def to_h
          capped = facets.each_with_index.select { |_facet, index| capped?(index) }.map { |facet, _index| facet.name }.uniq
          { total: count_of('total'), total_is: capped?('total') ? :capped : :exact, capped:, **ids, **counts }
        end

        # @param part [String]
        # @return [Integer]
        def count_of(part) = rows_of(part).sum { it[:count] }

        # @param part [String, Integer]
        # @return [Boolean] true when the vector search left out matches of what the part counts
        def capped?(part) = count_of("capped_#{part}").positive?

        # @return [Hash] ids:, when they were asked for
        def ids = rows_of('ids').to_h { [:ids, JSON.parse(it[:value] || '[]')] }

        # @return [Hash] each facet's counts by its name, those of metadata by key within it
        def counts
          facets.each_with_index.with_object({}) { |(facet, index), answer| facet.put(answer, facet.counted(rows_of(index.to_s))) }
        end

        # @param part [String]
        # @return [Array<Hash>]
        def rows_of(part) = rows.select { it[:part] == part }
      end
    end
  end
end
