# frozen_string_literal: true

class HTM
  class LongTermMemory
    # Vector similarity search using pgvector
    #
    # Performs semantic search by:
    # 1. Generating query embedding client-side
    # 2. Using pgvector cosine distance for similarity ranking
    # 3. Supporting timeframe and metadata filtering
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
      # @param timeframe [nil, Range, Array<Range>] Time range(s) to search (nil = no filter)
      # @param query [String] Search query
      # @param limit [Integer] Maximum results (capped at MAX_VECTOR_LIMIT)
      # @param embedding_service [Object] Service to generate embeddings
      # @param metadata [Hash] Filter by metadata fields (default: {})
      # @return [Array<Hash>] Matching nodes
      #
      def search(timeframe:, query:, limit:, embedding_service:, metadata: {})
        # Enforce limit to prevent DoS
        safe_limit = limit.to_i.clamp(1, MAX_VECTOR_LIMIT)

        HTM::Telemetry.measure(HTM::Telemetry.search_latency, 'strategy' => 'vector') do
          @cache.fetch(:search, timeframe, query, safe_limit, metadata) do
            search_uncached(timeframe:, query:, limit: safe_limit, embedding_service:, metadata:)
          end
        end
      end

      private

      # Uncached vector similarity search: the nearest rows, with access tracked
      #
      # Takes the keyword arguments of #fetch_vector_rows.
      #
      # @return [Array<Hash>] Matching nodes
      #
      def search_uncached(...) = accessed_rows(fetch_vector_rows(...))

      # Nodes nearest +query+ by cosine distance, without access tracking
      #
      # Shared by vector search and hybrid search's vector candidates.
      #
      # @param query [String] Search query
      # @param embedding_service [Object] Service to generate the query embedding
      # @param timeframe [nil, Range, Array<Range>] Time filter
      # @param metadata [Hash] Metadata filter
      # @param limit [Integer] Maximum rows
      # @return [Array<Hash>] rows with string keys, including 'similarity';
      #   [] when the embedding service returns no embedding
      #
      def fetch_vector_rows(query:, embedding_service:, timeframe:, metadata:, limit:)
        query_embedding = embedding_service.embed(query)
        unless usable_embedding?(query_embedding)
          HTM.logger.error("Invalid embedding returned from embedding service")
          return []
        end

        # Validates that every value is numeric before it reaches SQL
        embedding_str = HTM::SqlBuilder.sanitize_embedding(query_embedding)
        sql = HTM::SqlBuilder.vector_search_sql(HTM::SqlBuilder.filter_conditions(timeframe, metadata))

        HTM.db.fetch(sql, embedding_str, embedding_str, limit).all.map { it.transform_keys(&:to_s) }
      end

      # @param embedding [Object] What the embedding service returned
      # @return [Boolean] true for a non-empty Array
      #
      def usable_embedding?(embedding) = embedding.is_a?(Array) && embedding.any?
    end
  end
end
