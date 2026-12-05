# frozen_string_literal: true

class HTM
  class Config
    # Convenience readers for common nested settings, declared as data
    #
    # Each reader returns one value from a config section, converted to the
    # type HTM expects:
    #
    #   config.embedding_provider  # => embedding.provider as a Symbol
    #   config.chunk_size          # => chunking.chunk_size as an Integer
    #   config.openai_api_key      # => providers.openai.api_key
    #
    module Readers
      # Conversions applied to raw setting values
      TO_SYM = ->(value) { value&.to_sym }
      TO_I = :to_i.to_proc
      TO_F = :to_f.to_proc

      # reader => [section, key, conversion]
      SECTION_READERS = {
        embedding_provider: [:embedding, :provider, TO_SYM],
        embedding_model: %i[embedding model],
        embedding_dimensions: [:embedding, :dimensions, TO_I],
        embedding_timeout: [:embedding, :timeout, TO_I],
        max_embedding_dimension: [:embedding, :max_dimension, TO_I],
        tag_provider: [:tag, :provider, TO_SYM],
        tag_model: %i[tag model],
        tag_timeout: [:tag, :timeout, TO_I],
        max_tag_depth: [:tag, :max_depth, TO_I],
        proposition_provider: [:proposition, :provider, TO_SYM],
        proposition_model: %i[proposition model],
        proposition_timeout: [:proposition, :timeout, TO_I],
        extract_propositions: %i[proposition enabled],
        chunk_size: [:chunking, :chunk_size, TO_I],
        chunk_overlap: [:chunking, :chunk_overlap, TO_I],
        infer_event_time: %i[event_time infer],
        circuit_breaker_failure_threshold: [:circuit_breaker, :failure_threshold, TO_I],
        circuit_breaker_reset_timeout: [:circuit_breaker, :reset_timeout, TO_I],
        circuit_breaker_half_open_max_calls: [:circuit_breaker, :half_open_max_calls, TO_I],
        relevance_semantic_weight: [:relevance, :semantic_weight, TO_F],
        relevance_tag_weight: [:relevance, :tag_weight, TO_F],
        relevance_recency_weight: [:relevance, :recency_weight, TO_F],
        relevance_access_weight: [:relevance, :access_weight, TO_F],
        relevance_recency_half_life_hours: [:relevance, :recency_half_life_hours, TO_F],
        job_backend: [:job, :backend, TO_SYM],
        service_name: %i[service name]
      }.freeze

      # reader => [provider, key, default]
      PROVIDER_READERS = {
        openai_api_key: %i[openai api_key],
        openai_organization: %i[openai organization],
        openai_project: %i[openai project],
        anthropic_api_key: %i[anthropic api_key],
        gemini_api_key: %i[gemini api_key],
        azure_api_key: %i[azure api_key],
        azure_endpoint: %i[azure endpoint],
        azure_api_version: %i[azure api_version],
        lms_url: [:lms, :url, 'http://localhost:1234/v1'],
        lms_api_key: %i[lms api_key],
        apfel_url: %i[apfel url],
        huggingface_api_key: %i[huggingface api_key],
        openrouter_api_key: %i[openrouter api_key],
        bedrock_access_key: %i[bedrock access_key],
        bedrock_secret_key: %i[bedrock secret_key],
        bedrock_region: [:bedrock, :region, 'us-east-1'],
        deepseek_api_key: %i[deepseek api_key]
      }.freeze

      SECTION_READERS.each do |reader, (section, key, convert)|
        define_method(reader) do
          value = public_send(section).public_send(key)
          convert ? convert.call(value) : value
        end
      end

      PROVIDER_READERS.each do |reader, (provider, key, default)|
        define_method(reader) do
          providers.public_send(provider)&.public_send(key) || default
        end
      end
    end
  end
end
