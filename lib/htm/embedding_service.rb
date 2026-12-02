# frozen_string_literal: true

require_relative 'errors'

class HTM
  # Embedding Service - Processes and validates vector embeddings
  #
  # This service wraps the configured embedding generator and provides:
  # - Response validation
  # - Dimension handling (truncation to the column's dimension)
  # - Error handling and logging
  # - Storage formatting as a pgvector sparsevec literal
  # - Circuit breaker protection for external LLM failures
  #
  # The actual LLM call is delegated to HTM.configuration.embedding_generator
  #
  class EmbeddingService
    # Circuit breaker for embedding API calls
    @circuit_breaker = nil
    @circuit_breaker_mutex = Mutex.new

    class << self
      # Maximum embedding dimension: the configured limit, capped at the
      # declared dimension of the nodes.embedding sparsevec column
      #
      # @return [Integer]
      #
      def max_dimension
        [HTM.configuration.max_embedding_dimension, HTM::SqlBuilder::MAX_EMBEDDING_DIMENSION].min
      end

      # Get or create the circuit breaker for embedding service
      #
      # @return [HTM::CircuitBreaker] The circuit breaker instance
      #
      def circuit_breaker
        config = HTM.configuration
        @circuit_breaker_mutex.synchronize do
          @circuit_breaker ||= HTM::CircuitBreaker.new(
            name: 'embedding_service',
            failure_threshold: config.circuit_breaker_failure_threshold,
            reset_timeout: config.circuit_breaker_reset_timeout,
            half_open_max_calls: config.circuit_breaker_half_open_max_calls
          )
        end
      end

      # Reset the circuit breaker (useful for testing)
      #
      # @return [void]
      #
      def reset_circuit_breaker!
        @circuit_breaker_mutex.synchronize do
          @circuit_breaker&.reset!
        end
      end
    end

    # Generate embedding with validation and processing
    #
    # @param text [String] Text to embed
    # @return [Hash] Processed embedding with metadata
    #   {
    #     embedding: Array<Float>,           # Original embedding
    #     dimension: Integer,                # Original dimension
    #     storage_embedding: String          # Sparsevec literal for database storage
    #   }
    # @raise [CircuitBreakerOpenError] If circuit breaker is open
    #
    def self.generate(text)
      # Use circuit breaker to protect against cascading failures
      raw_embedding = circuit_breaker.call do
        HTM.configuration.embedding_generator.call(text)
      end

      validate_embedding!(raw_embedding)
      raw_embedding = truncate_embedding(raw_embedding)

      {
        embedding: raw_embedding,
        dimension: raw_embedding.length,
        storage_embedding: format_for_storage(raw_embedding)
      }
    rescue HTM::CircuitBreakerOpenError, HTM::EmbeddingError
      raise
    rescue StandardError => e
      HTM.logger.error "EmbeddingService: Failed to generate embedding: #{e.message}"
      raise HTM::EmbeddingError, "Embedding generation failed: #{e.message}"
    end

    # Validate embedding response format
    #
    # @param embedding [Object] Raw embedding from generator
    # @raise [HTM::EmbeddingError] if invalid
    #
    def self.validate_embedding!(embedding)
      unless embedding.is_a?(Array)
        raise HTM::EmbeddingError, "Embedding must be an Array, got #{embedding.class}"
      end

      if embedding.empty?
        raise HTM::EmbeddingError, "Embedding array is empty"
      end

      unless embedding.all?(Numeric)
        raise HTM::EmbeddingError, "Embedding must contain only numeric values"
      end

      # Check for NaN or Infinity
      return unless embedding.any? { |v| (v.respond_to?(:nan?) && v.nan?) || (v.respond_to?(:infinite?) && v.infinite?) }
      raise HTM::EmbeddingError, "Embedding contains NaN or Infinity values"
    end

    # Truncate embedding to max_dimension, logging when values are dropped
    #
    # @param embedding [Array<Float>] Original embedding
    # @return [Array<Float>] Embedding of at most max_dimension values
    #
    def self.truncate_embedding(embedding)
      max_dim = max_dimension
      return embedding if embedding.length <= max_dim

      HTM.logger.warn "EmbeddingService: Embedding dimension #{embedding.length} exceeds max #{max_dim}, truncating"
      embedding[0...max_dim]
    end

    # Format embedding for database storage
    #
    # @param embedding [Array<Float>] Embedding of at most max_dimension values
    # @return [String] pgvector sparsevec literal
    # @raise [HTM::EmbeddingError] If the embedding cannot be stored
    #
    def self.format_for_storage(embedding)
      HTM::SqlBuilder.sanitize_embedding(embedding)
    rescue ArgumentError => e
      raise HTM::EmbeddingError, e.message
    end
  end
end
