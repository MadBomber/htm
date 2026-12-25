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
      input = generator_input(text, role)
      # The circuit breaker protects against cascading failures
      processed(circuit_breaker.call { HTM.configuration.embedding_generator.call(input) })
    rescue HTM::CircuitBreakerOpenError, HTM::EmbeddingError
      raise
    rescue StandardError => e
      HTM.logger.error "EmbeddingService: Failed to generate embedding: #{e.message}"
      raise HTM::EmbeddingError, "Embedding generation failed: #{e.message}"
    end

    # Whether the configured generator can embed several texts in one request:
    # it answers `batch` (texts in, one vector per text out). The default
    # generator does. A lambda of your own does not, and gets one text a call.
    #
    # @return [Boolean]
    #
    def self.batches? = HTM::Config::Validator.implements?(HTM.configuration.embedding_generator, :batch)

    # Generate the embeddings of several texts, with one request when the
    # generator can (see .batches?). The request is one call for the circuit
    # breaker.
    #
    # @param texts [Array<String>]
    # @param role [Symbol] :document or :query, as for .generate; every text
    #   gets the role's prefix
    # @return [Array<Hash>] one per text, in order, each as .generate returns it
    # @raise [CircuitBreakerOpenError] If circuit breaker is open
    # @raise [HTM::EmbeddingError] If the request fails, or any vector is
    #   missing or invalid; no result of the batch is returned then
    #
    def self.generate_batch(texts, role: :document)
      return texts.map { generate(it, role:) } unless batches?

      failing_as(HTM::EmbeddingError, 'Batch embedding generation failed') do
        one_for_each!(request_batch(texts, role), texts.size).map { processed(it) }
      end
    end

    # @param texts [Array<String>]
    # @param role [Symbol] :document or :query
    # @return [Object] what the generator returned for all the texts, asked once
    #
    def self.request_batch(texts, role)
      inputs = texts.map { generator_input(it, role) }
      circuit_breaker.call { HTM.configuration.embedding_generator.batch(inputs) }
    end

    # What a generator is given for a text, alone or in a batch: the text
    # after its role's prefix. Every text that is embedded goes through here.
    #
    # @param text [String]
    # @param role [Symbol] :document or :query
    # @return [String]
    #
    def self.generator_input(text, role) = "#{HTM.configuration.embedding_prefix(role)}#{text}"

    # @param vectors [Object] what a generator returned for several texts
    # @param expected [Integer] how many texts it was given
    # @return [Array] the vectors
    # @raise [HTM::EmbeddingError] unless there is one for each text
    #
    def self.one_for_each!(vectors, expected)
      list = Array(vectors)
      received = list.size
      return list if received == expected

      raise HTM::EmbeddingError, "Expected #{expected} embeddings, got #{received}"
    end

    # A generator's embedding, checked and made ready to store
    #
    # @param raw_embedding [Array<Numeric>]
    # @return [Hash] see .generate
    # @raise [HTM::EmbeddingError] if invalid
    #
    def self.processed(raw_embedding)
      validate_embedding!(raw_embedding)
      embedding = truncate_embedding(raw_embedding)

      { embedding:, dimension: embedding.length, storage_embedding: format_for_storage(embedding) }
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
