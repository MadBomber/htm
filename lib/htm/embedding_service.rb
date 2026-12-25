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
    extend HTM::CircuitBreaker::Guarded

    class << self
      # Maximum embedding dimension: the configured limit, capped at the
      # declared dimension of the nodes.embedding sparsevec column
      #
      # @return [Integer]
      #
      def max_dimension
        [HTM.configuration.max_embedding_dimension, HTM::SqlBuilder::MAX_EMBEDDING_DIMENSION].min
      end
    end

    # Generate embedding with validation and processing
    #
    # The generator is given the text after the role's prefix
    # (HTM::Config::EmbeddingPrefixes); the text itself is not changed.
    #
    # @param text [String] Text to embed
    # @param role [Symbol] :document for text that is stored or compared with
    #   stored text, :query for text searched for
    # @return [Hash] Processed embedding with metadata
    #   {
    #     embedding: Array<Float>,           # Original embedding
    #     dimension: Integer,                # Original dimension
    #     storage_embedding: String          # Sparsevec literal for database storage
    #   }
    # @raise [CircuitBreakerOpenError] If circuit breaker is open
    #
    def self.generate(text, role: :document)
      raw_embedding = request(text, role)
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

    # Ask the generator for a text's embedding, its role's prefix put first,
    # through the circuit breaker, to protect against cascading failures
    #
    # @param text [String]
    # @param role [Symbol] :document or :query
    # @return [Object] what the generator returned
    #
    def self.request(text, role)
      config = HTM.configuration
      input = "#{config.embedding_prefix(role)}#{text}"
      circuit_breaker.call { config.embedding_generator.call(input) }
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
      return unless embedding.any? { it.is_a?(Float) && !it.finite? }

      raise HTM::EmbeddingError, "Embedding contains NaN or Infinity values"
    end

    # Truncate embedding to max_dimension, logging when values are dropped
    #
    # @param embedding [Array<Float>] Original embedding
    # @return [Array<Float>] Embedding of at most max_dimension values
    #
    def self.truncate_embedding(embedding)
      max_dim = max_dimension
      dimension = embedding.length
      return embedding if dimension <= max_dim

      HTM.logger.warn "EmbeddingService: Embedding dimension #{dimension} exceeds max #{max_dim}, truncating"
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
