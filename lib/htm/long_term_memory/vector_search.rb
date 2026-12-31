# frozen_string_literal: true

class HTM
  class LongTermMemory
    # Vector similarity search using pgvector
    #
    # Performs semantic search by:
    # 1. Generating query embedding client-side
    # 2. Using pgvector cosine distance for similarity ranking
    # 3. Supporting timeframe (event or recorded axis), as_of and metadata filtering
    #
    # Results are cached for performance.
    #
    # Security: All queries use parameterized placeholders to prevent SQL injection.
    #
    module VectorSearch
      # Maximum results to prevent DoS via unbounded queries
      MAX_VECTOR_LIMIT = 1000

      # Vector similarity search
      #
      # @param query [String] Search query
      # @param limit [Integer] Maximum results (capped at MAX_VECTOR_LIMIT)
      # @param embedding_service [Object] Service to generate embeddings
      # @param filters [HTM::SearchFilters] timeframe, metadata, time axis and as_of
      # @param explain [Boolean, nil] true adds 'explain' to each node: its rank and
      #   similarity in this search (see SearchExplanation)
      # @return [Array<Hash>] Matching nodes; each is recorded as accessed, cached result or not
      #
      def search(query:, limit:, embedding_service:, filters: HTM::SearchFilters.none, explain: nil, offset: 0)
        # Enforce limit to prevent DoS
        safe_limit = limit.to_i.clamp(1, MAX_VECTOR_LIMIT)

        rows = HTM::Telemetry.measure(HTM::Telemetry.search_latency, 'strategy' => 'vector') do
          @cache.fetch(:search, query, safe_limit, offset, *HTM::EmbeddingProfile.query_key, *filters.cache_key) do
            search_uncached(query:, limit: safe_limit, embedding_service:, filters:, offset:)
          end
        end
        accessed(SearchExplanation.for(explain).single(rows, :vector, offset))
      end

      private

      # Uncached vector similarity search: the nearest rows. Access is
      # recorded by the public searches, for the rows they return.
      #
      # Takes the keyword arguments of #fetch_vector_rows.
      #
      # @return [Array<Hash>] Matching nodes
      #
      def search_uncached(...) = fetch_vector_rows(...)

      # Nodes nearest +query+ by cosine distance, without access tracking
      #
      # Shared by vector search and hybrid search's vector candidates.
      #
      # @param query [String] Search query
      # @param embedding_service [Object] Service to generate the query embedding
      # @param filters [HTM::SearchFilters] Search filters
      # @param limit [Integer] Maximum rows
      # @return [Array<Hash>] rows with string keys, including 'similarity';
      #   [] when the embedding service returns no embedding
      #
      def fetch_vector_rows(query:, embedding_service:, filters:, limit:, offset: 0)
        query_embedding = HTM::EmbeddingProfile.embed_query(embedding_service, query)
        unless usable_embedding?(query_embedding)
          HTM.logger.error("Invalid embedding returned from embedding service")
          return []
        end

        # Validates that every value is numeric before it reaches SQL
        embedding_str = HTM::SqlBuilder.sanitize_embedding(query_embedding)
        sql = "#{HTM::SqlBuilder.vector_search_sql(['?'])} OFFSET ?"

        conditions = Sequel.lit(filters.conditions.join(' AND '))
        RankedPage.for(filters:, order: %w[similarity id], scores: %w[similarity], limit:, offset:).rows do |count, skipped|
          HTM.db.fetch(sql, embedding_str, conditions, embedding_str, count, skipped)
        end
      end

      # @param embedding [Object] What the embedding service returned
      # @return [Boolean] true for a non-empty Array
      #
      def usable_embedding?(embedding) = embedding.is_a?(Array) && embedding.any?
    end
  end
end
