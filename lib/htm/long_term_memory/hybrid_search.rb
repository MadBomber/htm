# frozen_string_literal: true

class HTM
  class LongTermMemory
    # Hybrid search using Reciprocal Rank Fusion (RRF)
    #
    # Performs up to five searches over the whole corpus and
    # merges the results:
    # 1. Vector similarity search for semantic matching (nearest neighbours
    #    of the query embedding)
    # 2. Full-text search for keyword matching
    # 3. Tag-based search for hierarchical category matching
    # 4. Entity search: when the query names entities memory knows (by name
    #    or alias, see HTM::EntityLookup.named_in), the nodes mentioning them.
    #    Nodes are ranked by the summed rarity weight of the named entities
    #    they mention (EntityRarity), so an entity few nodes mention counts for
    #    more than one most nodes mention; with entity.rarity_weighting off, by
    #    how many of them they mention. Nodes of equal weight (or count) share
    #    a rank, so each gets the same boost.
    #
    # 5. Relationship walk, when relationships.recall_enabled: the nodes one
    #    node_relationships edge away from the best vector matches, ranked by
    #    the summed weight of the edges that reach them (RelationshipWalk)
    #
    # No search filters another: a node that is semantically close to the
    # query but shares no keyword or tag with it is still found.
    #
    # Results are merged using RRF scoring. Nodes appearing in multiple
    # searches receive boosted scores, making them rank higher.
    #
    # Tag scoring uses hierarchical depth matching - the more levels of a
    # tag hierarchy that match, the higher the score contribution.
    #
    # RRF Formula: score = Σ 1/(k + rank) for each search where node appears.
    # Nodes with the same score (common among nodes only the entity search
    # found, which share a rank) come newest first, by id, so the order is
    # the same on every run.
    #
    # Results are cached for performance.
    #
    # Security: All queries use parameterized placeholders to prevent SQL injection.
    #
    module HybridSearch
      # Maximum results to prevent DoS via unbounded queries
      MAX_HYBRID_LIMIT = 1000

      # RRF constant - higher values reduce the impact of rank differences
      # 60 is the standard value from the original RRF paper
      RRF_K = 60

      # Multiplier for candidates from each search
      # We fetch more candidates than requested to ensure good fusion
      CANDIDATE_MULTIPLIER = 3

      # How many times more candidates each search gives when several of them
      # can be of one document (filters.distinct)
      DISTINCT_MULTIPLIER = 4

      # The single-CTE SQL for hybrid search
      module RrfSql
        # One ranked search in the RRF query
        #
        # @!attribute name [String] Table alias in rrf_scores
        # @!attribute table [String] Ranked CTE
        # @!attribute from [String] Candidates CTE the ranking reads
        # @!attribute ranked_column [String] Column the ranked CTE carries along
        # @!attribute order [String] Column ranked on, highest first
        # @!attribute ranking [String] Window function giving the rank: ROW_NUMBER()
        #   for a score that orders every row, DENSE_RANK() for one with many ties
        # @!attribute score_fields [Array<String>] Its fields in rrf_scores
        # @!attribute select_fields [Array<String>] Its fields in the final SELECT
        Source = Data.define(:name, :table, :from, :ranked_column, :order, :ranking, :score_fields, :select_fields) do
          # @return [String] the ranked CTE. ROW_NUMBER() breaks ties by id (newest
          #   first, as the final order does) so equal scores rank the same way
          #   whatever plan the query gets; DENSE_RANK() keeps ties together.
          def ranked_cte
            tiebreak = ranking == 'ROW_NUMBER()' ? ', id DESC' : ''
            <<~SQL.chomp
              #{table} AS (
                SELECT id, #{ranked_column}, #{ranking} OVER (ORDER BY #{order} DESC#{tiebreak}) as rank
                FROM #{from}
              )
            SQL
          end

          # @return [String] the source's id column in rrf_scores
          def id = "#{name}.id"

          # @return [String] the result column holding the node's rank in this source
          #   (the alias its first score field gives the rank, e.g. "fulltext_rank")
          def rank_key = score_fields.first[/ as (\w+)\z/, 1]

          # @return [String] the source's RRF term: 1/(k + rank), 0 when it did not rank the node
          def rank_term = "COALESCE(1.0/(#{RRF_K} + #{name}.rank), 0)"

          # @param joined_id [String, nil] the id of the sources before this one;
          #   nil for the first source
          # @return [String] the source's part of the FROM clause of rrf_scores
          def from_entry(joined_id)
            table_alias = "#{table} #{name}"
            joined_id ? "FULL OUTER JOIN #{table_alias} ON #{joined_id} = #{id}" : table_alias
          end
        end

        # The ranked searches, in the order the query joins them
        SOURCES = {
          fulltext: Source.new(name: 'fr', table: 'fulltext_ranked', from: 'fulltext_candidates',
                               ranked_column: 'text_rank', order: 'text_rank', ranking: 'ROW_NUMBER()',
                               score_fields: ['fr.rank as fulltext_rank', 'fr.text_rank'],
                               select_fields: ['rrf.fulltext_rank', 'COALESCE(rrf.text_rank, 0.0) as text_rank']),
          tags: Source.new(name: 'tr', table: 'tag_ranked', from: 'tag_candidates',
                           ranked_column: 'matched_tags', order: 'tag_match_count', ranking: 'ROW_NUMBER()',
                           score_fields: ['tr.rank as tag_rank', 'tr.matched_tags'],
                           select_fields: ['rrf.tag_rank', 'rrf.matched_tags']),
          vector: Source.new(name: 'vr', table: 'vector_ranked', from: 'vector_candidates',
                             ranked_column: 'similarity', order: 'similarity', ranking: 'ROW_NUMBER()',
                             score_fields: ['vr.rank as vector_rank', 'vr.similarity'],
                             select_fields: ['rrf.vector_rank', 'COALESCE(rrf.similarity, 0.0) as similarity']),
          entities: Source.new(name: 'er', table: 'entity_ranked', from: 'entity_candidates',
                               ranked_column: 'entity_matches', order: 'entity_matches', ranking: 'DENSE_RANK()',
                               score_fields: ['er.rank as entity_rank', 'er.entity_matches'],
                               select_fields: ['rrf.entity_rank', 'COALESCE(rrf.entity_matches, 0) as entity_matches']),
          relationships: Source.new(name: 'wr', table: 'relationship_ranked', from: 'relationship_candidates',
                                    ranked_column: 'relationship_weight', order: 'relationship_weight', ranking: 'DENSE_RANK()',
                                    score_fields: ['wr.rank as relationship_rank', 'wr.relationship_weight'],
                                    select_fields: ['rrf.relationship_rank',
                                                    'COALESCE(rrf.relationship_weight, 0.0) as relationship_weight'])
        }.freeze

        # The query, including or leaving out CTEs by the components available:
        # - Always: fulltext (tsvector + trigram) candidates
        # - With tag_literals: tag candidates
        # - With embedding_literal: vector candidates (nearest neighbours)
        # - With entity_values: entity candidates (nodes mentioning the entities the query names)
        # - With walk and vector candidates: relationship candidates (nodes tied to the best of those)
        #
        # @!attribute query_literal [String] SQL-escaped query string
        # @!attribute embedding_literal [String, nil] SQL-escaped embedding vector (nil to skip vector)
        # @!attribute tag_literals [String, nil] Comma-separated SQL-escaped tag names (nil to skip tags)
        # @!attribute entity_values [String, nil] "(entity id, named entity id), ..." rows mapping each
        #   member of a named entity's family to that entity (nil to skip entities)
        # @!attribute additional_sql [String] Extra WHERE conditions (no table alias)
        # @!attribute additional_sql_n [String] Extra WHERE conditions (with 'n.' alias)
        # @!attribute candidate_limit [Integer] Max candidates per source
        # @!attribute limit [Integer] Final result limit
        # @!attribute rarity_weighting [Boolean] Rank entity candidates by rarity weight
        #   (EntityRarity) instead of by how many named entities they mention; false when not given
        # @!attribute disabled_sources [Array<Symbol>] Names (keys of SOURCES) of the sources
        #   left out whatever the query has (search.disabled_sources); none when not given
        # @!attribute walk [RelationshipWalk, nil] The relationship walk (nil to skip it); none when not given
        # @!attribute document [String, nil] SQL expression (with 'n.' alias) for what the nodes of one
        #   document have in common: only its best node is a result (nil: every node is); nil when not given
        Query = Data.define(:query_literal, :embedding_literal, :tag_literals, :entity_values,
                            :additional_sql, :additional_sql_n, :candidate_limit, :limit, :rarity_weighting,
                            :disabled_sources, :walk, :document) do
          # @param rarity_weighting [Boolean]
          # @param disabled_sources [Array<Symbol>]
          # @param walk [RelationshipWalk, nil]
          # @param document [String, nil]
          # @param parts [Hash] the other members
          def initialize(rarity_weighting: false, disabled_sources: [], walk: nil, document: nil, **parts) = super

          # @param name [Symbol] a key of SOURCES
          # @return [Boolean] false for a source in disabled_sources
          def enabled?(name) = !disabled_sources.include?(name)

          # @return [Boolean] true when fulltext candidates take part
          def fulltext? = enabled?(:fulltext)

          # @return [Boolean] true when tag candidates take part
          def tags? = !tag_literals.nil? && enabled?(:tags)

          # @return [Boolean] true when vector similarity takes part
          def embedding? = !embedding_literal.nil? && enabled?(:vector)

          # @return [Boolean] true when entity candidates take part
          def entities? = !entity_values.nil? && enabled?(:entities)

          # @return [Boolean] true when the relationship walk takes part; it starts
          #   from the vector candidates, so never without them
          def relationships? = !walk.nil? && embedding? && enabled?(:relationships)

          # @return [Array<Source>] the sources taking part, in join order
          def sources
            SOURCES.merge(entities: entity_source)
                   .values_at(*[(:fulltext if fulltext?), (:tags if tags?), (:vector if embedding?), (:entities if entities?),
                                (:relationships if relationships?)].compact)
          end

          # @return [Source] the entity source, ranked on the rarity weight
          #   when rarity_weighting, else on entity_matches
          def entity_source
            source = SOURCES.fetch(:entities)
            rarity_weighting ? source.with(order: EntityRarity::WEIGHT_COLUMN) : source
          end

          # @return [String] Complete SQL query
          def to_sql
            <<~SQL
              WITH #{ctes.join(",\n")}
              SELECT #{select_fields.join(",\n         ")}
              FROM #{document ? 'rrf_best' : 'rrf_scores'} rrf
              JOIN nodes n ON n.id = rrf.id
              ORDER BY rrf.rrf_score DESC, rrf.id DESC
              LIMIT #{limit}
            SQL
          end

          # @return [Array<String>] the CTEs, in the order the query needs them
          def ctes
            [*fulltext_ctes, tag_candidates_cte, vector_candidates_cte, entity_candidates_cte, relationship_candidates_cte,
             *sources.map(&:ranked_cte), rrf_scores_cte, rrf_best_cte].compact
          end

          # @return [Array<String>] tsvector_matches, trigram_matches and fulltext_candidates;
          #   none when the fulltext source is disabled
          def fulltext_ctes
            return [] unless fulltext?

            [<<~SQL.chomp, <<~SQL.chomp, <<~SQL.chomp]
              tsvector_matches AS (
                SELECT id,
                       (1.0 + ts_rank(to_tsvector('english', content), plainto_tsquery('english', #{query_literal}))) as text_rank
                FROM nodes
                WHERE deleted_at IS NULL
                AND to_tsvector('english', content) @@ plainto_tsquery('english', #{query_literal})
                #{additional_sql}
              )
            SQL
              #{TrigramSql.cte(query_literal:, limit: candidate_limit, additional_sql:)}
            SQL
              fulltext_candidates AS (
                SELECT * FROM tsvector_matches
                UNION ALL
                SELECT * FROM trigram_matches
                ORDER BY text_rank DESC, id DESC
                LIMIT #{candidate_limit}
              )
            SQL
          end

          # The nodes under the most query tags (live links and tags only),
          # best first, so the LIMIT keeps the strongest tag matches. A node
          # is under a query tag when it carries that tag or one below it, so
          # a deeper match counts once for each level of the query tag it shares.
          #
          # @return [String, nil] the tag_candidates CTE; nil without tags
          def tag_candidates_cte
            return unless tags?

            <<~SQL.chomp
              tag_candidates AS (
                SELECT n.id, array_agg(DISTINCT w.name) as matched_tags, count(DISTINCT w.name) as tag_match_count
                FROM nodes n
                JOIN node_tags nt ON nt.node_id = n.id
                JOIN tags t ON t.id = nt.tag_id
                JOIN unnest(ARRAY[#{tag_literals}]::text[]) AS w(name)
                  ON #{HTM::TagVocabulary.under_sql('t', 'w.name')}
                WHERE n.deleted_at IS NULL
                AND nt.deleted_at IS NULL
                AND t.deleted_at IS NULL
                #{additional_sql_n}
                GROUP BY n.id
                ORDER BY tag_match_count DESC, n.id
                LIMIT #{candidate_limit}
              )
            SQL
          end

          # The nearest neighbours of the query embedding across all nodes,
          # independent of the fulltext and tag candidates. As in the :vector
          # strategy, PostgreSQL can answer it from the HNSW index on a large
          # table, and what that leaves out is found without it (NearestSql):
          # here, before the other searches' nodes hide that some are missing. Equal
          # distances come newest first, so which of them the LIMIT keeps does
          # not depend on the order of the rows in the table.
          #
          # @return [String, nil] the vector_candidates CTE; nil without an embedding
          def vector_candidates_cte
            return unless embedding?

            nearest = HTM::NearestSql.new(from: 'nodes', where: "deleted_at IS NULL AND embedding IS NOT NULL #{additional_sql}",
                                          distance: "embedding <=> #{embedding_literal}::sparsevec", columns: 'id', tiebreak: 'id DESC',
                                          limit: candidate_limit)
            <<~SQL.chomp
              vector_candidates AS (
                SELECT id, 1 - distance as similarity
                FROM (#{nearest.to_sql}) nearest
              )
            SQL
          end

          # The nodes mentioning the entities the query names, those mentioning
          # the most of them first. A mention counts for the named entity its
          # entity belongs to (the family), so merged names count once.
          # With rarity_weighting the nodes are ordered by the summed weight
          # of those entities instead (see EntityRarity).
          #
          # @return [String, nil] the entity_candidates CTE (with rarity_weighting,
          #   preceded by the CTEs it reads); nil without named entities
          def entity_candidates_cte
            return unless entities?
            return EntityRarity.ctes(entity_values:, additional_sql_n:, candidate_limit:) if rarity_weighting

            <<~SQL.chomp
              entity_candidates AS (
                SELECT n.id, count(DISTINCT named.entity_id) as entity_matches
                FROM nodes n
                JOIN node_entities ne ON ne.node_id = n.id
                JOIN (VALUES #{entity_values}) AS named(member_id, entity_id) ON named.member_id = ne.entity_id
                WHERE n.deleted_at IS NULL
                #{additional_sql_n}
                GROUP BY n.id
                ORDER BY entity_matches DESC, n.id DESC
                LIMIT #{candidate_limit}
              )
            SQL
          end

          # @return [String, nil] the CTEs of the relationship walk; nil when it takes no part
          def relationship_candidates_cte
            walk.ctes(additional_sql_n:, candidate_limit:) if relationships?
          end

          # @return [String] the rrf_scores CTE, joining the ranked sources
          def rrf_scores_cte
            fields = ["COALESCE(#{source_ids.join(', ')}) as id",
                      "#{sources.map(&:rank_term).join(' + ')} as rrf_score",
                      *sources.flat_map(&:score_fields)]
            <<~SQL.chomp
              rrf_scores AS (
                SELECT #{fields.join(",\n           ")}
                FROM #{from_clause}
              )
            SQL
          end

          # The best node of each document. The searches are fused by node
          # before, so a document is as good as its best node, not as many.
          #
          # @return [String, nil] the rrf_best CTE; nil when every node is a result
          def rrf_best_cte
            return unless document

            <<~SQL.chomp
              rrf_best AS (
                SELECT DISTINCT ON (#{document}) scored.*
                FROM rrf_scores scored
                JOIN nodes n ON n.id = scored.id
                ORDER BY #{document}, scored.rrf_score DESC, scored.id DESC
              )
            SQL
          end

          # @return [Array<String>] the id column of each source, in join order
          def source_ids = sources.map(&:id)

          # @return [String] the ranked sources, each joined (FULL OUTER JOIN) on the ids before it
          def from_clause
            sources.each_with_index.map { |source, index| source.from_entry(join_key(source_ids.first(index))) }.join("\n      ")
          end

          # @param ids [Array<String>] id columns of the sources already joined
          # @return [String, nil] nil before any source, the one id after one,
          #   else the first id that is not NULL
          def join_key(ids)
            return ids.first unless ids.size > 1

            "COALESCE(#{ids.join(', ')})"
          end

          # @return [Array<String>] the columns of the final SELECT
          def select_fields
            ["rrf.id", "n.content", "n.access_count", "n.restated_count", "n.created_at", "n.occurred_at", "n.token_count",
             "rrf.rrf_score", *sources.flat_map(&:select_fields)]
          end
        end
      end

      # Hybrid search using Reciprocal Rank Fusion
      #
      # @param query [String] Search query
      # @param limit [Integer] Maximum results (capped at MAX_HYBRID_LIMIT)
      # @param embedding_service [Object] Service to generate embeddings
      # @param candidate_limit [Integer] Base candidates per search; each search
      #   (fulltext, tags, vector) takes candidate_limit * CANDIDATE_MULTIPLIER
      # @param filters [HTM::SearchFilters] timeframe, metadata, time axis and as_of
      # @param explain [Boolean, nil] true adds 'explain' to each node: its rank and raw score
      #   in each search that found it, and its RRF score (see SearchExplanation)
      # @param reranker [Reranker, Reranker::FusedOrder] what is done with the fused candidates
      #   before the limit: FusedOrder (default) keeps their order, Reranker.configured reranks them
      # @param sources [Array<Symbol>, nil] the searches to fuse, of RrfSql::SOURCES (nil: all but
      #   search.disabled_sources). Leaving out :tags also leaves out the tag extractor, a model.
      # @return [Array<Hash>] Matching nodes; each is recorded as accessed, cached result or not
      #
      def search_hybrid(query:, limit:, embedding_service:, candidate_limit: 100, filters: HTM::SearchFilters.none, explain: nil,
                        reranker: Reranker::FusedOrder, sources: nil, offset: 0)
        # Enforce limits to prevent DoS
        safe_limit = limit.to_i.clamp(1, MAX_HYBRID_LIMIT)
        safe_candidates = [candidate_limit.to_i, 1].max

        config = HTM.config
        disabled_sources = disabled_search_sources(sources, config)
        rows = HTM::Telemetry.measure(HTM::Telemetry.search_latency, 'strategy' => 'hybrid') do
          @cache.fetch(:hybrid, query, safe_limit, offset, safe_candidates, config.entity_rarity_weighting,
                       disabled_sources, *HTM::EmbeddingProfile.query_key(config),
                       *RelationshipWalk.configured(config).to_h.values,
                       *reranker.cache_key, *filters.cache_key) do
            fused = search_hybrid_rrf(query, embedding_service,
                                      filter_sql: build_rrf_filter_sql(filters),
                                      limits: { candidate_limit: safe_candidates * candidate_multiplier(filters),
                                                limit: [reranker.pool(safe_limit), offset + safe_limit].max },
                                      disabled_sources:)
            RerankedPage.new(reranker:, limit: safe_limit, offset:)
                        .rows(query, fused, now: filters.now || filters.as_of || Time.now)
          end
        end
        accessed(reranker.explain(SearchExplanation.for(explain), rows))
      end

      private

      # @param filters [HTM::SearchFilters]
      # @return [Integer] nodes each search gives for one of candidate_limit
      #
      def candidate_multiplier(filters) = CANDIDATE_MULTIPLIER * (filters.distinct ? DISTINCT_MULTIPLIER : 1)

      # @param sources [Array<Symbol>, nil] the searches a caller chose
      # @param config [HTM::Config]
      # @return [Array<Symbol>] the searches left out: all it did not choose, or
      #   search.disabled_sources when it chose none
      #
      def disabled_search_sources(sources, config = HTM.config)
        sources ? RrfSql::SOURCES.keys - sources : config.search_disabled_sources
      end

      # Hybrid search using Reciprocal Rank Fusion
      #
      # Uses a single SQL CTE query instead of three round-trips:
      # 1. Fulltext, tag, vector and entity candidates are each retrieved
      #    from the whole corpus (top candidate_limit per search)
      # 2. Each list is ranked on its own score
      # 3. RRF scoring merges the rankings; a node in more than one list
      #    gets a term from each, so it ranks above nodes found once
      #
      # @param query [String] Search query
      # @param embedding_service [Object] Service to generate query embedding
      # @param filter_sql [Hash] additional_sql:, additional_sql_n:, document: (see #build_rrf_filter_sql)
      # @param limits [Hash] candidate_limit: (per search), limit: (results)
      # @param disabled_sources [Array<Symbol>] the searches left out (see #disabled_search_sources)
      # @return [Array<Hash>] Merged results with RRF scores
      #
      def search_hybrid_rrf(query, embedding_service, filter_sql:, limits:, disabled_sources:)
        config = HTM.config
        tag_info = disabled_sources.include?(:tags) ? { search_tags: [], tag_depth_map: {} } : extract_rrf_tag_info(query)
        embedding = HTM::EmbeddingProfile.embed_query(embedding_service, query) unless disabled_sources.include?(:vector)
        literals = build_rrf_literals(query, tag_info[:search_tags], embedding)
        rrf_query = RrfSql::Query.new(**literals, **filter_sql, **limits.transform_values(&:to_i),
                                      entity_values: EntitySignal.values(HTM::EntityLookup.named_in(query)),
                                      rarity_weighting: config.entity_rarity_weighting, disabled_sources:,
                                      walk: RelationshipWalk.configured(config))
        return [] if rrf_query.sources.empty?

        post_process_rrf_results(HTM.db.fetch(rrf_query.to_sql).all, tag_info[:tag_depth_map])
      end

      # @param query [String] Search query
      # @return [Hash] search_tags: (the stored tags matching the query's
      #   extracted tags, plus the extracted tags and their ancestors, which
      #   need not be stored: nodes carry only their most specific tags),
      #   tag_depth_map: (see #build_tag_depth_map)
      #
      def extract_rrf_tag_info(query)
        extraction      = query_tag_matches(query)
        extracted_tags  = extraction[:extracted] || []
        matched_db_tags = extraction[:matched]   || []
        {
          search_tags:   (matched_db_tags + extracted_tags.flat_map { HTM::Models::Tag.expand_hierarchy(it) }).uniq,
          tag_depth_map: build_tag_depth_map(extracted_tags)
        }
      end

      # @param query [String] Search query
      # @param search_tags [Array<String>] Tags to search for
      # @param query_embedding [Object] What the embedding service returned for the query
      # @return [Hash] query_literal:, embedding_literal: (nil without a usable
      #   embedding), tag_literals: (nil without tags), all SQL-escaped
      #
      def build_rrf_literals(query, search_tags, query_embedding)
        {
          query_literal: sql_literal(query),
          embedding_literal: (sql_literal(HTM::SqlBuilder.sanitize_embedding(query_embedding)) if usable_embedding?(query_embedding)),
          tag_literals: (search_tags.map { sql_literal(it) }.join(', ') if search_tags.any?)
        }
      end

      # @param value [Object] Value to put in SQL
      # @return [String] the value as a quoted SQL literal
      #
      def sql_literal(value) = HTM.db.literal(value)

      # @param filters [HTM::SearchFilters] Search filters
      # @return [Hash] additional_sql: and additional_sql_n: ("AND ..." suffixes
      #   without and with the 'n.' alias), and document: (what tells documents apart, or nil)
      #
      def build_rrf_filter_sql(filters)
        {
          additional_sql:   filters.and_sql,
          additional_sql_n: filters.and_sql(table_alias: 'n'),
          document:         filters.distinct&.text_sql('n')
        }
      end

      # @param results [Array<Hash>] rrf_scores rows
      # @param tag_depth_map [Hash] see #build_tag_depth_map
      # @return [Array<Hash>] the rows, see RrfRows.normalize
      #
      def post_process_rrf_results(results, tag_depth_map)
        results.map { RrfRows.normalize(it, tag_depth_map) }
      end

      # Build the single-CTE SQL for hybrid search
      #
      # @param parts [Hash] The members of RrfSql::Query
      # @return [String] Complete SQL query
      #
      def build_hybrid_cte_sql(**) = RrfSql::Query.new(**).to_sql

      # @param extracted_tags [Array<String>] Tags extracted from query
      # @return [Hash] Map of tag/prefix to depth info (see TagDepth.map)
      #
      def build_tag_depth_map(extracted_tags) = TagDepth.map(extracted_tags)

      # @param matched_tags [Array<String>] Tags the node has that matched
      # @param tag_depth_map [Hash] Map of tag/prefix to depth info
      # @return [Float] Normalized score (0.0 to 1.0), see TagDepth.score
      #
      def calculate_tag_depth_score(matched_tags, tag_depth_map) = TagDepth.score(matched_tags, tag_depth_map)

      # @param pg_array [String, Array, Sequel::Postgres::PGArray, nil] PostgreSQL array or Ruby array
      # @return [Array<String>] Parsed array, see RrfRows.parse_pg_array
      #
      def parse_pg_array(pg_array) = RrfRows.parse_pg_array(pg_array)

      # Merge three result sets using Reciprocal Rank Fusion
      #
      # RRF score = Σ 1/(k + rank) for each list where the item appears
      #
      # Items appearing in multiple lists naturally get higher scores
      # because they receive contributions from multiple ranks.
      #
      # @param vector_results [Array<Hash>] Vector search results (ordered by similarity)
      # @param fulltext_results [Array<Hash>] Fulltext search results (ordered by text_rank)
      # @param tag_results [Array<Hash>] Tag search results (ordered by tag_depth_score)
      # @return [Array<Hash>] Merged results sorted by RRF score
      #
      def merge_with_rrf(vector_results, fulltext_results, tag_results = [])
        RrfMerger.new
                 .add('vector', vector_results)
                 .add('fulltext', fulltext_results)
                 .add('tags', tag_results)
                 .results
      end

      # The entity signal: which nodes the entities a query names boost
      module EntitySignal
        class << self
          # @param entities [Array<HTM::Models::Entity>] the entities the query names
          # @return [String, nil] SQL VALUES rows "(member id, entity id)" pairing
          #   every member of each entity's family with the entity; nil for no entities
          #
          def values(entities)
            rows = entities.flat_map { |entity| entity.family_ids.map { "(#{it.to_i}, #{entity.id.to_i})" } }
            rows.join(', ') unless rows.empty?
          end
        end
      end

      # The rows hybrid search returns
      module RrfRows
        # The rank column of each search, by the name it has in a row's sources
        RANK_KEYS = { 'vector' => 'vector_rank', 'fulltext' => 'fulltext_rank', 'tags' => 'tag_rank',
                      'entities' => 'entity_rank', 'relationships' => 'relationship_rank' }.freeze

        class << self
          # Give an rrf_scores row string keys, parsed matched_tags, a
          # tag_depth_score, the sources that found it, Float scores, its
          # entity_matches (how many of the query's entities it mentions), and
          # every rank key (nil for a source that did not find it)
          #
          # @param row [Hash] rrf_scores row
          # @param tag_depth_map [Hash] see TagDepth.map
          # @return [Hash]
          #
          def normalize(row, tag_depth_map)
            result = row.transform_keys(&:to_s)
            matched_tags = parse_pg_array(result['matched_tags'])
            result.merge!(
              'matched_tags'    => matched_tags,
              'tag_depth_score' => TagDepth.score(matched_tags, tag_depth_map),
              'sources'         => sources(result),
              **numbers(result)
            )
            result.merge!(RANK_KEYS.values.to_h { [it, result[it]] })
          end

          # @param row [Hash] rrf_scores row with string keys
          # @return [Hash] its scores as Floats and its entity_matches as an Integer (0.0 and 0 when absent)
          #
          def numbers(row)
            {
              'similarity'     => row['similarity'].to_f,
              'text_rank'      => row['text_rank'].to_f,
              'entity_matches' => row['entity_matches'].to_i,
              'relationship_weight' => row['relationship_weight'].to_f,
              'rrf_score' => row['rrf_score'].to_f
            }
          end

          # @param row [Hash] rrf_scores row with string keys
          # @return [Array<String>] 'vector', 'fulltext', 'tags', 'entities' and 'relationships',
          #   for each search that ranked the row
          #
          def sources(row) = RANK_KEYS.filter_map { |source, rank_key| source if row[rank_key] }

          # Parse PostgreSQL array string to Ruby array
          #
          # @param pg_array [String, Array, Sequel::Postgres::PGArray, nil] PostgreSQL array or Ruby array
          # @return [Array<String>] Parsed array
          #
          def parse_pg_array(pg_array)
            pg_array.is_a?(String) ? parse_pg_array_literal(pg_array) : Array(pg_array)
          end

          # @param text [String] PostgreSQL array literal ({val1,val2,val3})
          # @return [Array<String>] the values, unquoted; [text] for other text
          #
          def parse_pg_array_literal(text)
            return [] if text.empty?
            return [text] unless text.start_with?('{') && text.end_with?('}')

            text[1..-2].split(',').map { it.gsub(/^"|"$/, '') }
          end
        end
      end

      # Hierarchical depth scoring of the tags a node matched
      #
      # Scoring: For a query tag "database:postgresql:extensions" (3 levels):
      # - Node with "database:postgresql:extensions" = 3/3 = 1.0
      # - Node with "database:postgresql" = 2/3 = 0.67
      # - Node with "database" = 1/3 = 0.33
      module TagDepth
        class << self
          # Build a map of tag prefixes to their depth information
          #
          # For tag "database:postgresql:extensions":
          # - "database" => { depth: 1, max_depth: 3 }
          # - "database:postgresql" => { depth: 2, max_depth: 3 }
          # - "database:postgresql:extensions" => { depth: 3, max_depth: 3 }
          #
          # @param extracted_tags [Array<String>] Tags extracted from query
          # @return [Hash] Map of tag/prefix to depth info
          #
          def map(extracted_tags)
            extracted_tags.each_with_object({}) { |tag, depth_map| add_prefixes(depth_map, tag.split(':')) }
          end

          # Add an entry for each prefix of a tag, keeping the highest
          # max_depth when a prefix appears in several tags
          #
          # @param depth_map [Hash] Map of tag/prefix to depth info (modified in-place)
          # @param levels [Array<String>] The tag split into its levels
          # @return [void]
          #
          def add_prefixes(depth_map, levels)
            max_depth = levels.size
            (1..max_depth).each do |depth|
              prefix = levels[0, depth].join(':')
              known = depth_map[prefix]
              depth_map[prefix] = { depth:, max_depth: } if known.nil? || known[:max_depth] < max_depth
            end
          end

          # Calculate depth score for a node's matched tags
          #
          # The score is based on how deeply the matched tags align with
          # the extracted query tags. More levels matched = higher score.
          #
          # @param matched_tags [Array<String>] Tags the node has that matched
          # @param depth_map [Hash] Map of tag/prefix to depth info
          # @return [Float] Normalized score (0.0 to 1.0)
          #
          def score(matched_tags, depth_map)
            return 0.0 if matched_tags.empty? || depth_map.empty?

            best_score = [0.0, *matched_tags.map { tag_score(it, depth_map) }].max

            # Bonus for multiple tag matches (capped at 0.2 extra)
            multi_match_bonus = [(matched_tags.size - 1) * 0.05, 0.2].min

            [best_score + multi_match_bonus, 1.0].min
          end

          # @param tag [String] A tag the node matched
          # @param depth_map [Hash] Map of tag/prefix to depth info
          # @return [Float] depth / max_depth for a tag in the map (e.g.
          #   "database:postgresql" for query tag "database:postgresql:extensions"
          #   gives 2/3), else its score as a parent of an extracted tag
          #
          def tag_score(tag, depth_map)
            info = depth_map[tag]
            return info[:depth].to_f / info[:max_depth] if info

            parent_score(tag, depth_map)
          end

          # @param tag [String] A tag not in the depth map
          # @param depth_map [Hash] Map of tag/prefix to depth info
          # @return [Float] the best levels / max_depth over the prefixes the tag
          #   is a parent of; 0.0 when it is a parent of none
          #
          def parent_score(tag, depth_map)
            child_prefix = "#{tag}:"
            levels = tag.split(':').size.to_f
            depth_map.filter_map { |prefix, info| levels / info[:max_depth] if prefix.start_with?(child_prefix) }.max || 0.0
          end
        end
      end

      # Merges ranked result lists with Reciprocal Rank Fusion
      class RrfMerger
        # The rank key and the result fields each source sets on an entry
        SOURCE_FIELDS = {
          'vector'   => ['vector_rank', %w[similarity]],
          'fulltext' => ['fulltext_rank', %w[text_rank]],
          'tags'     => ['tag_rank', %w[tag_depth_score matched_tags]]
        }.freeze

        def initialize
          @entries = {}
        end

        # Add one source's results, best first
        #
        # @param source [String] 'vector', 'fulltext' or 'tags'
        # @param results [Array<Hash>] Results with string keys
        # @return [RrfMerger] self
        #
        def add(source, results)
          rank_key, fields = SOURCE_FIELDS.fetch(source)
          results.each.with_index(1) do |result, rank|
            entry = (@entries[result['id']] ||= blank_entry(result))
            credit(entry, rank, fields.to_h { [it, result[it]] }.merge(rank_key => rank, 'sources' => [*entry['sources'], source]))
          end
          self
        end

        # @return [Array<Hash>] the merged entries, highest RRF score first
        #
        def results = @entries.values.sort_by { -it['rrf_score'] }

        private

        # @param result [Hash] The first result seen for a node
        # @return [Hash] an entry with the node's fields and no score yet
        #
        def blank_entry(result)
          %w[id content access_count restated_count created_at occurred_at token_count].to_h { [it, result[it]] }.merge(
            'similarity' => 0.0, 'text_rank' => 0.0, 'tag_depth_score' => 0.0, 'matched_tags' => [],
            'rrf_score' => 0.0, 'vector_rank' => nil, 'fulltext_rank' => nil, 'tag_rank' => nil, 'sources' => []
          )
        end

        # Add 1/(k + rank) to the entry's RRF score and set the source's fields
        #
        # @param entry [Hash] Merged entry (modified in-place)
        # @param rank [Integer] 1-based rank in the source
        # @param fields [Hash] Fields the source sets
        # @return [Hash] the entry
        #
        def credit(entry, rank, fields)
          entry['rrf_score'] += 1.0 / (RRF_K + rank)
          entry.merge!(fields)
        end
      end
    end
  end
end
