# frozen_string_literal: true

class HTM
  class LongTermMemory
    # Tag management operations for LongTermMemory
    #
    # Handles hierarchical tag operations including:
    # - Adding tags to nodes
    # - Querying nodes by topic/tag
    # - Tag relationship analysis
    # - Batch tag loading (N+1 prevention)
    # - Query-to-tag matching
    #
    # Security: All queries use parameterized placeholders and LIKE patterns
    # are sanitized to prevent SQL injection.
    #
    module TagOperations
      # Maximum results to prevent DoS via unbounded queries
      MAX_TAG_QUERY_LIMIT = 1000
      MAX_TAG_SAMPLE_SIZE = 50

      # Default trigram similarity threshold for fuzzy tag search (0.0-1.0)
      # Lower = more fuzzy matches, higher = stricter matching
      DEFAULT_TAG_SIMILARITY_THRESHOLD = 0.3

      # Cache TTL for popular tags (5 minutes)
      # This eliminates expensive RANDOM() queries on every tag extraction
      POPULAR_TAGS_CACHE_TTL = 300

      # How nodes_by_topic matches tag names against the topic path
      TOPIC_MATCHERS = {
        exact: ->(dataset, topic_path, _min_similarity) { dataset.where(Sequel[:tags][:name] => topic_path) },
        fuzzy: lambda do |dataset, topic_path, min_similarity|
          dataset.where(Sequel.lit("similarity(tags.name, ?) >= ?", topic_path, min_similarity.to_f.clamp(0.0, 1.0)))
        end,
        prefix: lambda do |dataset, topic_path, _min_similarity|
          dataset.where(HTM::Models::Tag.prefix_condition(topic_path))
        end
      }.freeze

      # A value per key, computed at most once per TTL, shared across threads
      class ExpiringValue
        # @param ttl [Numeric] Seconds the value stays fresh
        #
        def initialize(ttl)
          @ttl = ttl
          @mutex = Mutex.new
          @values = {} # key => [value, expires_at]
        end

        # The value, recomputed by the block when it has never been computed
        # or has expired
        #
        # @param now [Time] Current time
        # @param key [Object] What the value is for
        # @yield Computes a fresh value
        # @return [Object]
        #
        def fetch(now = Time.now, key: nil)
          @mutex.synchronize do
            @values.delete_if { |_key, (_value, expires_at)| now > expires_at }
            (@values[key] ||= [yield, now + @ttl]).first
          end
        end

        # Forget the values, so the next fetch computes them
        #
        # @return [void]
        #
        def clear
          @mutex.synchronize { @values.clear }
        end
      end

      # The UNION parts of the query that matches stored tags to tags extracted
      # from a search query. Each part is [SQL, bind params], or nil when it
      # has nothing to match.
      module TagMatchSql
        class << self
          # @param parts [Array<Array(String, Array)>] [SQL, bind params] parts
          # @param limit [Integer] Maximum tag names
          # @return [Array(String, Array), nil] the distinct tag names any part
          #   selects, sorted; nil without parts
          #
          def union(parts, limit)
            return if parts.empty?

            ["SELECT DISTINCT name FROM (#{parts.map(&:first).join(' UNION ')}) AS matches ORDER BY name LIMIT ?",
             [*parts.flat_map(&:last), limit]]
          end

          # @param levels [Array<String>] A tag split into its levels
          # @return [Array<String>] The paths of the tag's ancestors, root first
          #   (["a", "b", "c"] => ["a", "a:b"])
          #
          def parent_paths(levels) = (1...levels.size).map { levels[0, it].join(':') }

          # @param tags [Array<Array<String>>] Tags, each split into its levels
          # @return [Array<String>] The distinct paths of their ancestors
          #
          def parent_paths_of(tags) = tags.flat_map { parent_paths(it) }.uniq

          # @param names [Array<String>] Tag names
          # @param priority [Integer] Priority column value
          # @return [Array(String, Array), nil] the tags named +names+
          #
          def name_in(names, priority)
            return if names.empty?

            places = Array.new(names.size, '?').join(', ')
            ["(SELECT name, #{priority} as priority FROM tags WHERE IN_NAMESPACE(tags) AND name IN (#{places}))", names]
          end

          # @param components [Array<String>] Tag levels
          # @return [Array(String, Array), nil] the tags with a component at any level
          #
          def component(components)
            return if components.empty?

            conditions = Array.new(components.size, "(name = ? OR name LIKE ? OR name LIKE ? OR name LIKE ?)")
            ["(SELECT name, 3 as priority FROM tags WHERE IN_NAMESPACE(tags) AND (#{conditions.join(' OR ')}))",
             components.flat_map { component_params(it) }]
          end

          # @param component [String] Tag level
          # @return [Array<String>] Bind params matching the component as the whole
          #   tag, its root, its leaf, or a middle level (LIKE wildcards escaped)
          #
          def component_params(component)
            safe = HTM::SqlBuilder.sanitize_like_pattern(component)
            [component, "#{safe}:%", "%:#{safe}", "%:#{safe}:%"]
          end

          # @param components [Array<String>] Tag levels
          # @param min_similarity [Float] Minimum trigram similarity (clamped to 0.0-1.0)
          # @return [Array(String, Array), nil] the tags similar to a component
          #
          def trigram(components, min_similarity)
            return if components.empty?

            safe_similarity = min_similarity.to_f.clamp(0.0, 1.0)
            conditions = Array.new(components.size, "similarity(name, ?) >= ?")
            ["(SELECT name, 4 as priority FROM tags WHERE IN_NAMESPACE(tags) AND (#{conditions.join(' OR ')}))",
             components.flat_map { [it, safe_similarity] }]
          end
        end
      end

      # Popular tag names, shared by every LongTermMemory
      @popular_tag_names = ExpiringValue.new(POPULAR_TAGS_CACHE_TTL)

      class << self
        # @return [ExpiringValue] Cache of popular tag names for ontology context
        attr_reader :popular_tag_names
      end

      # Add a tag to a node, creating the tag when it does not exist
      #
      # Only the tag itself is linked. Its ancestors are implied by its name:
      # a node tagged "database:postgresql:extensions" is found under
      # "database" and "database:postgresql" by prefix (see #nodes_by_topic
      # and RelevanceScorer#search_by_tags).
      #
      # @param node_id [Integer] Node database ID
      # @param tag [String] Tag name
      # @return [void]
      # @raise [HTM::NotFoundError] when no such node is in the namespace
      #
      # @example
      #   add_tag(node_id: 123, tag: "database:postgresql:extensions")
      #
      def add_tag(node_id:, tag:)
        raise HTM::NotFoundError, "Node not found: #{node_id}" if HTM::Models::Node.with_deleted.where(id: node_id).empty?

        HTM::Models::NodeTag.link_names(node_id:, names: [tag])
      rescue Sequel::UniqueConstraintViolation
        # Tag association already exists, ignore
      end

      # Retrieve nodes by ontological topic
      #
      # @param topic_path [String] Topic hierarchy path
      # @param exact [Boolean] Exact match only (highest priority)
      # @param fuzzy [Boolean] Use trigram similarity for typo-tolerant search
      # @param min_similarity [Float] Minimum similarity for fuzzy mode (0.0-1.0)
      # @param limit [Integer] Maximum results (capped at MAX_TAG_QUERY_LIMIT)
      # @return [Array<Hash>] Matching nodes
      #
      # Matching modes (in order of precedence):
      # - exact: true - Only exact tag name match
      # - fuzzy: true - Trigram similarity search (typo-tolerant)
      # - default - LIKE prefix match (e.g., "database" matches "database:postgresql")
      #
      def nodes_by_topic(topic_path, exact: nil, fuzzy: nil, min_similarity: DEFAULT_TAG_SIMILARITY_THRESHOLD, limit: 50)
        safe_limit = limit.to_i.clamp(1, MAX_TAG_QUERY_LIMIT)
        # The first mode asked for wins; with neither, match by prefix
        mode = { exact:, fuzzy: }.find { |_mode, wanted| wanted }&.first || :prefix
        node_ids = node_ids_for_topic(topic_path, mode, min_similarity)
        return [] if node_ids.empty?

        HTM::Models::Node
          .where(id: node_ids)
          .order(Sequel.desc(:created_at))
          .limit(safe_limit)
          .all
          .map(&:to_hash)
      end

      # Get topic relationships (co-occurrence)
      #
      # @param min_shared_nodes [Integer] Minimum shared nodes
      # @param limit [Integer] Maximum relationships (capped at MAX_TAG_QUERY_LIMIT)
      # @return [Array<Hash>] Topic relationships
      #
      def topic_relationships(min_shared_nodes: 2, limit: 50)
        # Enforce limit to prevent DoS
        safe_limit = limit.to_i.clamp(1, MAX_TAG_QUERY_LIMIT)
        safe_min = [min_shared_nodes.to_i, 1].max

        sql = <<~SQL
          SELECT t1.name AS topic1, t2.name AS topic2, COUNT(DISTINCT nt1.node_id) AS shared_nodes
          FROM tags t1
          JOIN node_tags nt1 ON t1.id = nt1.tag_id
          JOIN nodes n ON n.id = nt1.node_id
          JOIN node_tags nt2 ON nt1.node_id = nt2.node_id
          JOIN tags t2 ON nt2.tag_id = t2.id
          WHERE t1.name < t2.name
            AND t1.deleted_at IS NULL AND t2.deleted_at IS NULL
            AND nt1.deleted_at IS NULL AND nt2.deleted_at IS NULL
            AND n.deleted_at IS NULL
            AND IN_NAMESPACE(t1) AND IN_NAMESPACE(t2) AND IN_NAMESPACE(n)
          GROUP BY t1.name, t2.name
          HAVING COUNT(DISTINCT nt1.node_id) >= ?
          ORDER BY shared_nodes DESC, topic1, topic2
          LIMIT ?
        SQL

        HTM::Namespace.fetch(sql, safe_min, safe_limit).all.map { |row| row.transform_keys(&:to_s) }
      end

      # Get topics for a specific node
      #
      # @param node_id [Integer] Node database ID
      # @return [Array<String>] Topic paths
      #
      def node_topics(node_id)
        HTM::Models::Tag
          .join(:node_tags, tag_id: :id)
          .where(Sequel[:node_tags][:node_id] => node_id)
          .order(:name)
          .select_map(:name)
      end

      # Get tags for a specific node
      #
      # @param node_id [Integer] Node database ID
      # @return [Array<String>] Tag names
      #
      def get_node_tags(node_id)
        HTM::Models::Tag
          .join(:node_tags, tag_id: :id)
          .where(Sequel[:node_tags][:node_id] => node_id)
          .select_map(:name)
      rescue Sequel::Error => e
        HTM.logger.error("Failed to retrieve tags for node #{node_id}: #{e.message}")
        []
      end

      # Batch load tags for multiple nodes (avoids N+1 queries)
      #
      # @param node_ids [Array<Integer>] Node database IDs
      # @return [Hash<Integer, Array<String>>] Map of node_id to array of tag names
      #
      def batch_load_node_tags(node_ids)
        return {} if node_ids.empty?

        # Single query to get all tags for all nodes
        results = HTM::Models::NodeTag
                  .join(:tags, id: :tag_id)
                  .where(node_id: node_ids)
                  .where(HTM::Namespace.condition(:tags))
                  .select_map([:node_id, Sequel[:tags][:name]])

        # Group by node_id
        results.group_by(&:first).transform_values { |pairs| pairs.map(&:last) }
      rescue Sequel::Error => e
        HTM.logger.error("Failed to batch load tags: #{e.message}")
        {}
      end

      # Get most popular tags, without the reserved (HTM::ReservedTags)
      #
      # @param limit [Integer] Number of tags to return (capped at MAX_TAG_QUERY_LIMIT)
      # @param timeframe [Range, nil] Optional time range filter
      # @return [Array<Hash>] Tags with usage counts
      #
      def popular_tags(limit: 20, timeframe: nil)
        safe_limit = limit.to_i.clamp(1, MAX_TAG_QUERY_LIMIT)
        query = base_popular_tags_query
        query = filter_by_timeframe(query, timeframe) if timeframe
        query.order(Sequel.desc(:usage_count)).limit(safe_limit).all
             .map { |tag| { name: tag[:name], usage_count: tag[:usage_count].to_i } }
      end

      # Fuzzy search for tags using trigram similarity
      #
      # Uses PostgreSQL pg_trgm extension to find tags that are similar
      # to the query string, tolerating typos and partial matches.
      #
      # @param query [String] Search query (tag name or partial)
      # @param limit [Integer] Maximum results (capped at MAX_TAG_QUERY_LIMIT)
      # @param min_similarity [Float] Minimum similarity threshold (0.0-1.0)
      # @return [Array<Hash>] Matching tags with similarity scores
      #   Each hash contains: { name: String, similarity: Float }
      #
      def search_tags(query, limit: 20, min_similarity: DEFAULT_TAG_SIMILARITY_THRESHOLD)
        return [] if query.nil? || query.strip.empty?

        # Enforce limits
        safe_limit = limit.to_i.clamp(1, MAX_TAG_QUERY_LIMIT)
        safe_similarity = min_similarity.to_f.clamp(0.0, 1.0)

        sql = <<~SQL
          SELECT name, similarity(name, ?) as similarity
          FROM tags
          WHERE IN_NAMESPACE(tags) AND similarity(name, ?) >= ?
          ORDER BY similarity DESC, name
          LIMIT ?
        SQL

        HTM::Namespace.fetch(sql, query, query, safe_similarity, safe_limit)
                      .all
                      .map { |row| { name: row[:name], similarity: row[:similarity].to_f } }
      rescue Sequel::Error => e
        HTM.logger.error("Failed to search tags: #{e.message}")
        []
      end

      # Find tags that match terms in the query
      #
      # Searches the tags table for tags where any hierarchy level matches
      # query words. Uses semantic extraction via LLM to find relevant tags.
      #
      # @param query [String] Search query
      # @return [Array<String>] Matching tag names (see #query_tag_matches for the extracted tags too)
      #
      def find_query_matching_tags(query) = query_tag_matches(query)[:matched]

      # Tags extracted from the query, and the stored tags they match
      #
      # Performance: Uses a single UNION query instead of multiple sequential queries.
      #
      # @param query [String] Search query
      # @return [Hash] { extracted: [...], matched: [...] }
      #
      def query_tag_matches(query)
        return { extracted: [], matched: [] } if query.nil? || query.strip.empty?

        # OPTIMIZATION: Use cached popular tags instead of expensive RANDOM() query
        # This saves 50-300ms per call by avoiding a full table sort
        extracted_tags = HTM::TagService.extract(query, existing_ontology: cached_popular_tags)

        { extracted: extracted_tags, matched: stored_tags_for(extracted_tags) }
      end

      private

      # Get cached popular tags for ontology context
      #
      # Uses TTL cache to avoid expensive repeated queries.
      # Returns array of tag names for the TagService to use as ontology context,
      # without the over-used ones (see HTM::TagUsage).
      #
      # @return [Array<String>] Popular tag names
      #
      def cached_popular_tags
        TagOperations.popular_tag_names.fetch(key: HTM::Namespace.current.reads) do
          HTM::TagUsage.without_overused(popular_tags(limit: MAX_TAG_SAMPLE_SIZE).map { it[:name] })
        end
      rescue StandardError => e
        HTM.logger.error("Failed to fetch cached popular tags: #{e.message}")
        []
      end

      # Stored tags for the tags extracted from a query. A vocabulary term
      # stands for itself and what is below it; its levels are not words to
      # search for ("diseases" would match every disease).
      #
      # @param extracted_tags [Array<String>]
      # @return [Array<String>] Matched tag names
      #
      def stored_tags_for(extracted_tags)
        terms, others = HTM::TagVocabulary.split(extracted_tags)
        HTM::TagVocabulary.tags_under(terms, limit: MAX_TAG_SAMPLE_SIZE) | tags_matching_extracted(others)
      end

      # Stored tags matching +extracted_tags+ exactly, by one of their parent
      # paths, or by one of their levels
      #
      # @param extracted_tags [Array<String>] Tags extracted from a query
      # @return [Array<String>] Matched tag names
      #
      def tags_matching_extracted(extracted_tags)
        levels = extracted_tags.map { it.split(':') }

        find_matching_tags_unified(
          exact_candidates: extracted_tags,
          prefix_candidates: TagMatchSql.parent_paths_of(levels),
          component_candidates: levels.flatten.uniq
        )
      end

      # Find matching tags using a single unified query
      #
      # Uses UNION to combine exact, prefix, component, and trigram matching
      # in a single database round-trip.
      #
      # Matching strategies (in priority order):
      # 1. Exact matches - tag name exactly equals candidate
      # 2. Prefix matches - tag name equals parent path component
      # 3. Component matches - tag contains component at any hierarchy level
      # 4. Trigram matches - fuzzy similarity search on the components (typo-tolerant fallback)
      #
      # @param exact_candidates [Array<String>] Tags to match exactly
      # @param prefix_candidates [Array<String>] Prefixes to match
      # @param component_candidates [Array<String>] Components to search for
      # @param min_similarity [Float] Minimum similarity for trigram matching
      # @return [Array<String>] Matched tag names
      #
      def find_matching_tags_unified(exact_candidates:, prefix_candidates:, component_candidates:,
                                     min_similarity: DEFAULT_TAG_SIMILARITY_THRESHOLD)
        sql, params = TagMatchSql.union(
          [
            TagMatchSql.name_in(exact_candidates, 1),
            TagMatchSql.name_in(prefix_candidates, 2),
            TagMatchSql.component(component_candidates),
            TagMatchSql.trigram(component_candidates, min_similarity)
          ].compact,
          MAX_TAG_QUERY_LIMIT
        )
        return [] unless sql

        HTM::Namespace.fetch(sql, *params).all.map { it[:name] }
      rescue Sequel::Error => e
        HTM.logger.error("Failed to find matching tags: #{e.message}")
        []
      end

      def base_popular_tags_query
        tags = Sequel[:tags]
        node_tags = Sequel[:node_tags]
        tag_name = tags[:name]
        HTM::Models::Tag
          .join(:node_tags, tag_id: :id)
          .join(:nodes, id: node_tags[:node_id])
          .where(HTM::Namespace.condition(:nodes))
          .exclude(Sequel.lit(HTM::ReservedTags.sql('tags')))
          .group(tags[:id], tag_name)
          .select(tag_name, Sequel.function(:count, node_tags[:id]).as(:usage_count))
      end

      def filter_by_timeframe(query, timeframe)
        created_at = Sequel[:nodes][:created_at]
        query
          .where(created_at >= timeframe.begin)
          .where(created_at <= timeframe.end)
      end

      # @param topic_path [String] Topic hierarchy path
      # @param mode [Symbol] A TOPIC_MATCHERS key: :exact, :fuzzy or :prefix
      # @param min_similarity [Float] Minimum similarity for :fuzzy
      # @return [Array<Integer>] IDs of the nodes with a matching tag
      #
      def node_ids_for_topic(topic_path, mode, min_similarity)
        node_id = Sequel[:nodes][:id]
        tagged_nodes = HTM::Models::Node
                       .select(node_id)
                       .join(:node_tags, node_id: :id)
                       .join(:tags, id: Sequel[:node_tags][:tag_id])
                       .where(HTM::Namespace.condition(:tags))
                       .distinct

        TOPIC_MATCHERS.fetch(mode).call(tagged_nodes, topic_path, min_similarity).select_map(node_id)
      end
    end
  end
end
