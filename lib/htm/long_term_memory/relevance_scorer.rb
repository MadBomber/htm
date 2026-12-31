# frozen_string_literal: true

class HTM
  class LongTermMemory
    # Relevance scoring for search results
    #
    # Combines multiple signals to calculate dynamic relevance:
    # - Vector similarity (semantic match) - config.relevance_semantic_weight (default: 0.5)
    # - Tag overlap (categorical match) - config.relevance_tag_weight (default: 0.3)
    # - Recency (freshness) - config.relevance_recency_weight (default: 0.1)
    # - Access frequency (how often it was recalled) - config.relevance_access_weight (default: 0.05)
    # - Restatement (how often it was stated) - config.relevance_restated_weight (default: 0.05)
    #
    # Recency decay uses configurable half-life: config.relevance_recency_half_life_hours (default: 168 = 1 week)
    #
    # Also provides tag similarity calculations using hierarchical Jaccard.
    #
    module RelevanceScorer
      # Default score when signal is unavailable
      DEFAULT_NEUTRAL_SCORE = 0.5

      # Access frequency normalization
      ACCESS_SCORE_NORMALIZER = 10.0

      # Restated count at which the restatement score reaches 1.0
      RESTATED_SATURATION = 32

      # Final score scaling
      RELEVANCE_SCALE = 10.0
      RELEVANCE_RANGE = (0.0..10.0)

      # Configurable scoring weights (via HTM.configuration)
      def weight_semantic
        HTM.configuration.relevance_semantic_weight
      end

      def weight_tag
        HTM.configuration.relevance_tag_weight
      end

      def weight_recency
        HTM.configuration.relevance_recency_weight
      end

      def weight_access
        HTM.configuration.relevance_access_weight
      end

      def weight_restated
        HTM.configuration.relevance_restated_weight
      end

      def recency_half_life_hours
        HTM.configuration.relevance_recency_half_life_hours
      end

      # Calculate dynamic relevance score for a node given query context
      #
      # @param node [Hash] Node data with similarity, tags, occurred_at (else created_at), access_count, restated_count
      # @param query_tags [Array<String>] Tags associated with the query
      # @param node_tags [Array<String>, nil] Pre-loaded tags for this node (avoids N+1 query)
      # @param now [Time, nil] the moment the node's age is measured from (nil: the current time)
      # @return [Float] Composite relevance score (RELEVANCE_MIN to RELEVANCE_MAX)
      #
      def calculate_relevance(node:, query_tags: [], node_tags: nil, now: nil)
        node_tags ||= get_node_tags(node['id'])

        # Weighted composite with final scaling
        relevance = (
          (semantic_score(node) * weight_semantic) +
          (tag_score(query_tags, node_tags) * weight_tag) +
          (recency_score(node['occurred_at'] || node['created_at'], now) * weight_recency) +
          (access_score(node['access_count']) * weight_access) +
          (restated_score(node['restated_count']) * weight_restated)
        ) * RELEVANCE_SCALE

        relevance.clamp(RELEVANCE_RANGE)
      end

      # Search with dynamic relevance scoring
      #
      # Returns nodes with calculated relevance scores based on query context.
      # With filters.now set, a node's age is measured from that moment.
      #
      # @param limit [Integer] Maximum results
      # @param query [String, nil] Search query
      # @param query_tags [Array<String>] Tags to match
      # @param embedding_service [Object, nil] Service to generate embeddings
      # @param filters [HTM::SearchFilters] timeframe, metadata, time axis and as_of
      # @param explain [Boolean, nil] true adds 'explain' to each node: its rank and
      #   raw score in the search that found the candidates, and the relevance
      #   score as an adjustment (see SearchExplanation)
      # @return [Array<Hash>] Nodes with relevance scores; the nodes returned
      #   (not the wider candidate set) are recorded as accessed
      #
      def search_with_relevance(query: nil, query_tags: [], limit: 20, embedding_service: nil, filters: HTM::SearchFilters.none,
                                explain: nil)
        explanation = SearchExplanation.for(explain)
        # Explained before normalizing, while the candidates hold their raw scores
        candidates = explanation.candidates(relevance_candidates(query, embedding_service, { filters:, limit: limit * 2 }))

        # Normalize similarity and text_rank to [0,1] across all candidates
        # before scoring so weighted sum is unbiased (ts_rank is unbounded,
        # similarity is already [0,1] but may be narrow)
        normalize_scores_batch(candidates)

        scored = enrich_nodes_with_relevance(candidates, query_tags:, now: filters.now)
        accessed(explanation.adjusted(scored.take(limit), 'relevance', 'relevance'))
      end

      # Fetch candidates by timeframe using raw SQL (avoids ORM overhead)
      #
      # @param options [Hash] filters: (HTM::SearchFilters), limit: (Integer), offset: (Integer, default 0)
      # @return [Array<Hash>] Candidate nodes as hashes, latest first on the filters' time axis
      #
      def fetch_candidates_by_timeframe(options)
        filters     = options.fetch(:filters)
        time_column = filters.time_column
        sql = <<~SQL
          SELECT id, content, access_count, restated_count, created_at, occurred_at, token_count
          FROM nodes
          WHERE deleted_at IS NULL ?
          ORDER BY #{time_column} DESC, id DESC
          LIMIT ? OFFSET ?
        SQL

        page = RankedPage.for(filters:, order: [time_column, 'id'], scores: [],
                              limit: options.fetch(:limit), offset: options.fetch(:offset, 0))
        page.rows { |count, skipped| HTM.db.fetch(sql, Sequel.lit(filters.and_sql), count, skipped) }
      end

      # Search nodes by tags
      #
      # @param tags [Array<String>] Tags to search for
      # @param match [Symbol] :any (a node carries at least one tag) or :all (every tag)
      # @param filters [HTM::SearchFilters] timeframe, metadata, time axis and as_of
      # @param limit [Integer] Maximum results
      # @return [Array<Hash>] Matching nodes with relevance scores; each is recorded as accessed
      #
      def search_by_tags(tags:, match: :any, filters: HTM::SearchFilters.none, limit: 20)
        return [] if tags.empty?

        nodes = TagSearch.rows(TagSearch.query(tags, match, filters).limit(limit))
        accessed(enrich_nodes_with_relevance(nodes, query_tags: tags, now: filters.now))
      end

      private

      # Candidates for search_with_relevance: vector search with a query and
      # an embedding service, full-text search with only a query, else the
      # newest nodes
      #
      # @param query [String, nil] Search query
      # @param embedding_service [Object, nil] Service to generate embeddings
      # @param filters [Hash] filters: (HTM::SearchFilters), limit:
      # @return [Array<Hash>] Candidate nodes with string keys
      #
      def relevance_candidates(query, embedding_service, filters)
        if query && embedding_service
          search_uncached(query:, embedding_service:, **filters)
        elsif query
          search_fulltext_uncached(query:, **filters)
        else
          # Raw SQL avoids instantiating ORM objects
          fetch_candidates_by_timeframe(filters)
        end
      end

      # Score each node against +query_tags+, in place, adding 'relevance' and 'tags'
      #
      # @param nodes [Array<Hash>] Nodes with string keys
      # @param query_tags [Array<String>] Tags associated with the query
      # @param now [Time, nil] the moment ages are measured from (nil: the current time)
      # @return [Array<Hash>] the nodes, most relevant first
      #
      def enrich_nodes_with_relevance(nodes, query_tags:, now: nil)
        tags_by_node = batch_load_node_tags(nodes.map { it['id'] })
        scored = nodes.each do |node|
          node_tags = tags_by_node[node['id']] || []
          node.merge!('relevance' => calculate_relevance(node:, query_tags:, node_tags:, now:), 'tags' => node_tags)
        end
        scored.sort_by { -it['relevance'] }
      end

      # @param node [Hash] Node data, with 'similarity' when it came from vector search
      # @return [Float] the vector similarity, or DEFAULT_NEUTRAL_SCORE without one
      #
      def semantic_score(node) = node['similarity']&.to_f || DEFAULT_NEUTRAL_SCORE

      # @param query_tags [Array<String>] Tags associated with the query
      # @param node_tags [Array<String>] Tags of the node
      # @return [Float] hierarchical Jaccard similarity, or DEFAULT_NEUTRAL_SCORE
      #   when either side has no tags
      #
      def tag_score(query_tags, node_tags)
        return DEFAULT_NEUTRAL_SCORE if query_tags.empty? || node_tags.empty?

        HierarchicalJaccard.similarity(query_tags, node_tags)
      end

      # Exponential decay with the configured half-life. A memory from after
      # +now+ (a planned event) counts as brand-new, so it scores no higher
      # than one from this moment.
      #
      # @param created_at [Time, String] When the memory happened, or was created
      # @param now [Time, nil] the moment its age is measured from (nil: the
      #   current time)
      # @return [Float] 1.0 for a brand-new node, falling toward 0.0 with age
      #
      def recency_score(created_at, now = nil)
        age = [now, Time.now].compact.first - Time.parse(created_at.to_s)
        Math.exp(-age.clamp(0..) / 3600.0 / recency_half_life_hours)
      end

      # Log-normalized access frequency
      #
      # @param access_count [Integer, nil] Times the node was accessed
      # @return [Float]
      #
      def access_score(access_count) = Math.log(1 + access_count.to_i) / ACCESS_SCORE_NORMALIZER

      # How often the memory has been stated, on a logarithmic scale that
      # flattens quickly: 0.0 for a memory stated once (or a row without the
      # count), 0.2 for twice, 0.69 for eleven times, 1.0 from
      # RESTATED_SATURATION on
      #
      # @param restated_count [Integer, nil] nodes.restated_count
      # @return [Float] 0.0 to 1.0
      #
      def restated_score(restated_count)
        count = [restated_count.to_i, 1].max
        [Math.log(count) / Math.log(RESTATED_SATURATION), 1.0].min
      end

      # Min-max normalize signal columns across all candidates to [0, 1]
      #
      # Normalizes 'similarity' and 'text_rank' in-place so the weighted
      # composite in calculate_relevance is not biased by different scales
      # (ts_rank is unbounded, similarity is [0,1]).
      #
      # Handles edge cases:
      # - Single element: no-op (already effectively normalized)
      # - All-same values: maps to 1.0 (avoids division by zero)
      # - Missing keys: skips normalization for that signal
      #
      # @param candidates [Array<Hash>] Candidate nodes (modified in-place)
      # @return [Array<Hash>] Same array, normalized
      #
      def normalize_scores_batch(candidates)
        return candidates if candidates.size <= 1

        %w[similarity text_rank].each { normalize_signal(candidates, it) }
        candidates
      end

      # Min-max normalize one signal across +candidates+, in place
      #
      # @param candidates [Array<Hash>] Candidate nodes (modified in-place)
      # @param key [String] Signal column ('similarity' or 'text_rank')
      # @return [void]
      #
      def normalize_signal(candidates, key)
        min_val, max_val = signal_values(candidates, key).minmax
        return unless min_val

        candidates.each { |candidate| rescale_signal(candidate, key, min_val, max_val) }
      end

      # @return [Array<Float>] the values the candidates have for +key+
      def signal_values(candidates, key) = candidates.filter_map { it[key]&.to_f }

      # Map +candidate+[+key+] from [min_val, max_val] to [0, 1]; 1.0 when the
      # range is empty. A missing or nil signal stays as it is.
      #
      # @param candidate [Hash] Candidate node (modified in-place)
      # @param key [String] Signal column
      # @param min_val [Float] Lowest value of the signal
      # @param max_val [Float] Highest value of the signal
      # @return [void]
      #
      def rescale_signal(candidate, key, min_val, max_val)
        value = candidate[key] or return

        range = max_val - min_val
        candidate[key] = range.zero? ? 1.0 : (value.to_f - min_val) / range
      end

      # The dataset behind RelevanceScorer#search_by_tags
      module TagSearch
        # Columns a tag search returns for each node
        COLUMNS = %i[id content access_count restated_count created_at occurred_at token_count].freeze

        # How a match mode narrows the nodes under any of the wanted tags
        MATCHES = {
          any: ->(query, _tag_count) { query },
          all: lambda do |query, tag_count|
            query.group(Sequel[:nodes][:id])
                 .having(Sequel.function(:count, Sequel[:wanted][:name]).distinct =~ tag_count)
          end
        }.freeze

        class << self
          # Distinct nodes under +tags+ that pass +filters+
          #
          # A node is under a tag when it carries that tag or one below it:
          # "database" finds a node tagged "database:postgresql".
          #
          # @param tags [Array<String>] Tag names
          # @param match [Symbol] :any (under at least one of the tags) or :all (under every tag)
          # @param filters [HTM::SearchFilters] timeframe, metadata, axis, as_of (SearchFilters.none for none)
          # @return [Sequel::Dataset]
          # @raise [KeyError] For a match mode other than :any or :all
          #
          def query(tags, match, filters)
            nodes = Sequel[:nodes]
            wanted = tags.uniq
            tagged = HTM::Models::Node
                     .select(*COLUMNS.map { nodes[it] })
                     .join(:node_tags, node_id: :id)
                     .join(:tags, id: Sequel[:node_tags][:tag_id])
                     .join(wanted_tags(wanted), Sequel.lit(HTM::TagVocabulary.under_sql('tags', 'wanted.name')))
                     .distinct
            filters.conditions(table_alias: 'nodes').reduce(MATCHES.fetch(match).call(tagged, wanted.size)) do |query, condition|
              query.where(Sequel.lit(condition))
            end
          end

          # @param names [Array<String>] Tag names
          # @return [Sequel::SQL::AliasedExpression] the names as the rows of wanted(name)
          #
          def wanted_tags(names)
            HTM.db.values(names.map { [it] }).as(:wanted, [:name])
          end

          # @param dataset [Sequel::Dataset] Node rows selected by #query
          # @return [Array<Hash>] the rows, with string keys
          #
          def rows(dataset) = dataset.all.map { it.values.slice(*COLUMNS).transform_keys(&:to_s) }
        end
      end

      # Weighted hierarchical Jaccard similarity between two sets of tags
      #
      # Compares hierarchical tags ("a:b:c") accounting for partial matches at
      # different levels.
      #
      # Performance: O(n*m) where n,m are tag counts, but with:
      # - Pre-computed splits to avoid repeated String#split
      # - Comparison limited to tags sharing a root category
      # - Set-based exact match fast path
      module HierarchicalJaccard
        # Weight a tag left out for its different root category adds, with no similarity
        NON_MATCHING_ROOT_WEIGHT = 0.5

        class << self
          # @param set_a [Array<String>] First set of hierarchical tags
          # @param set_b [Array<String>] Second set of hierarchical tags
          # @return [Float] Weighted similarity (0.0-1.0)
          #
          def similarity(set_a, set_b)
            return 0.0 if set_a.empty? || set_b.empty?

            # Fast path: the same tags on both sides
            exact_matches = (set_a & set_b).size
            return 1.0 if exact_matches == set_a.size && exact_matches == set_b.size

            weighted_similarity, weights = sum_terms(terms(set_a, set_b))
            weights.positive? ? weighted_similarity / weights : 0.0
          end

          # @param tags [Array<String>] Hierarchical tags ("a:b:c")
          # @return [Array<Array<String>>] each tag split into its levels
          #
          def split(tags) = tags.map { it.split(':') }

          # The [similarity * weight, weight] terms of every tag of set A
          #
          # @param set_a [Array<String>] First set of hierarchical tags
          # @param set_b [Array<String>] Second set of hierarchical tags
          # @return [Array<Array(Float, Float)>]
          #
          def terms(set_a, set_b)
            hierarchies_b = split(set_b)
            roots_b = hierarchies_b.group_by(&:first)
            split(set_a).flat_map { tag_terms(it, hierarchies_b, roots_b) }
          end

          # The [similarity * weight, weight] terms one tag of set A adds
          #
          # The tag is compared with the B tags sharing its root category, or
          # with every B tag when none does. Each B tag left out adds
          # NON_MATCHING_ROOT_WEIGHT with no similarity.
          #
          # @param parts_a [Array<String>] Tag hierarchy from set A
          # @param hierarchies_b [Array<Array<String>>] Tag hierarchies of set B
          # @param roots_b [Hash{String => Array<Array<String>>}] hierarchies_b by root
          # @return [Array<Array(Float, Float)>]
          #
          def tag_terms(parts_a, hierarchies_b, roots_b)
            candidates = roots_b.fetch(parts_a.first) { hierarchies_b }
            matched = candidates.map do |parts_b|
              similarity, weight = level_similarity(parts_a, parts_b)
              [similarity * weight, weight]
            end
            matched + Array.new(hierarchies_b.size - candidates.size) { [0.0, NON_MATCHING_ROOT_WEIGHT] }
          end

          # Totals of the terms, added in order one at a time
          #
          # @param terms [Array<Array(Float, Float)>] [similarity * weight, weight] terms
          # @return [Array(Float, Float)] [weighted similarity, weights]
          #
          def sum_terms(terms)
            terms.inject([0.0, 0.0]) do |(weighted_sum, weight_sum), (weighted, weight)|
              [weighted_sum + weighted, weight_sum + weight]
            end
          end

          # Similarity between two pre-split hierarchical tags
          #
          # @param parts_a [Array<String>] First tag hierarchy (pre-split)
          # @param parts_b [Array<String>] Second tag hierarchy (pre-split)
          # @return [Array(Float, Float)] [similarity, weight] both in range 0.0-1.0:
          #   the share of levels in common from the root, and 1 / the deeper depth
          #
          def level_similarity(parts_a, parts_b)
            min_depth, max_depth = [parts_a.length, parts_b.length].minmax
            common_levels = parts_a.first(min_depth).zip(parts_b).take_while { |level_a, level_b| level_a == level_b }.size

            [common_levels.to_f / max_depth, 1.0 / max_depth]
          end
        end
      end
    end
  end
end
