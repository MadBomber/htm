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

      # A list as YAML gives it, or a comma- or space-separated String as an
      # environment variable does
      #
      # @param value [Array, String, nil]
      # @return [Array<String>]
      def self.list(value) = (value.is_a?(String) ? value.split(/[\s,]+/) : Array(value)).map(&:to_s).reject(&:empty?)

      # domain.namespaces as namespace => profile names
      #
      # @param value [#to_h, nil] each value: see .list
      # @return [Hash{String => Array<String>}]
      # @raise [HTM::DomainError] when it is not a mapping
      def self.profiles_by_namespace(value)
        value.to_h.to_h { |namespace, profiles| [namespace.to_s, list(profiles)] }
      rescue NoMethodError, TypeError, ArgumentError
        raise HTM::DomainError, "domain.namespaces must map a namespace to its profiles (got #{value.inspect})"
      end

      # search.disabled_sources as source names
      #
      # @param value [Array, String, nil] see .list
      # @return [Array<Symbol>]
      def self.source_list(value) = list(value).map { it.downcase.to_sym }.uniq

      # write_gate.mode as a Symbol. A bare `off` in YAML arrives as false.
      #
      # @param value [Symbol, String, Boolean, nil]
      # @return [Symbol] :off for nil and false
      def self.gate_mode(value) = value ? value.to_s.strip.downcase.to_sym : :off

      # Regular expressions from their sources. A String is one pattern, never
      # split: a pattern may hold commas and spaces.
      #
      # @param value [Array<String, Regexp>, String, Regexp, nil]
      # @return [Array<Regexp>]
      # @raise [RegexpError] for a source that is not a regular expression
      def self.patterns(value)
        Array(value).filter_map do |source|
          next source if source.is_a?(Regexp)

          text = source.to_s
          Regexp.new(text) unless text.empty?
        end
      end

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
        tag_max_sample_share: [:tag, :max_sample_share, TO_F],
        tag_reserved_prefixes: [:tag, :reserved_prefixes, method(:list)],
        tag_mode: [:tag, :mode, TO_SYM],
        tag_candidate_limit: [:tag, :candidate_limit, TO_I],
        proposition_provider: [:proposition, :provider, TO_SYM],
        proposition_model: %i[proposition model],
        proposition_timeout: [:proposition, :timeout, TO_I],
        extract_propositions: %i[proposition enabled],
        proposition_context_limit: [:proposition, :context_limit, TO_I],
        proposition_existing_limit: [:proposition, :existing_limit, TO_I],
        proposition_tag_mode: [:proposition, :tag_mode, TO_SYM],
        proposition_batch_embeddings: %i[proposition batch_embeddings],
        entity_timeout: [:entity, :timeout, TO_I],
        extract_entities: %i[entity enabled],
        entity_min_confidence: [:entity, :min_confidence, TO_F],
        entity_resolution: [:entity, :resolution, TO_SYM],
        entity_fuzzy_threshold: [:entity, :fuzzy_threshold, TO_F],
        entity_context_limit: [:entity, :context_limit, TO_I],
        entity_max_name_length: [:entity, :max_name_length, TO_I],
        entity_frontmatter_people: [:entity, :frontmatter_people, method(:list)],
        entity_rarity_weighting: %i[entity rarity_weighting],
        domain_profiles: [:domain, :profiles, method(:list)],
        domain_path: %i[domain path],
        domain_namespaces: [:domain, :namespaces, method(:profiles_by_namespace)],
        search_disabled_sources: [:search, :disabled_sources, method(:source_list)],
        rerank_enabled: %i[rerank enabled],
        rerank_candidates: [:rerank, :candidates, TO_I],
        rerank_max_adjustment: [:rerank, :max_adjustment, TO_F],
        rerank_recency_weight: [:rerank, :recency_weight, TO_F],
        rerank_restated_weight: [:rerank, :restated_weight, TO_F],
        rerank_confidence_weight: [:rerank, :confidence_weight, TO_F],
        rerank_diversity: [:rerank, :diversity, TO_F],
        chunk_size: [:chunking, :chunk_size, TO_I],
        chunk_overlap: [:chunking, :chunk_overlap, TO_I],
        infer_event_time: %i[event_time infer],
        write_gate_mode: [:write_gate, :mode, method(:gate_mode)],
        write_gate_noise_threshold: [:write_gate, :noise_threshold, TO_F],
        write_gate_ignore_patterns: [:write_gate, :ignore_patterns, method(:patterns)],
        write_gate_check_files: %i[write_gate check_files],
        profile_max_entries: [:profile, :max_entries, TO_I],
        profile_max_entry_length: [:profile, :max_entry_length, TO_I],
        circuit_breaker_failure_threshold: [:circuit_breaker, :failure_threshold, TO_I],
        circuit_breaker_reset_timeout: [:circuit_breaker, :reset_timeout, TO_I],
        circuit_breaker_half_open_max_calls: [:circuit_breaker, :half_open_max_calls, TO_I],
        relevance_semantic_weight: [:relevance, :semantic_weight, TO_F],
        relevance_tag_weight: [:relevance, :tag_weight, TO_F],
        relevance_recency_weight: [:relevance, :recency_weight, TO_F],
        relevance_access_weight: [:relevance, :access_weight, TO_F],
        relevance_restated_weight: [:relevance, :restated_weight, TO_F],
        dedup_enabled: %i[dedup enabled],
        dedup_max_distance: [:dedup, :max_distance, TO_F],
        relevance_recency_half_life_hours: [:relevance, :recency_half_life_hours, TO_F],
        relationship_max_neighbors: [:relationships, :max_neighbors, TO_I],
        relationship_min_similarity: [:relationships, :min_similarity, TO_F],
        relationship_recall_enabled: %i[relationships recall_enabled],
        relationship_seed_limit: [:relationships, :seed_limit, TO_I],
        relationship_seed_min_similarity: [:relationships, :seed_min_similarity, TO_F],
        relationship_max_neighbors_per_seed: [:relationships, :max_neighbors_per_seed, TO_I],
        job_backend: [:job, :backend, TO_SYM],
        job_permanent_failures: [:job, :permanent_failures, TO_SYM],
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

      # A list setting as type names, whether it was given as a list or as
      # one comma-separated String (the env var form)
      #
      # @param value [Array, String, Symbol, nil]
      # @return [Array<String>] lowercase, words joined by "_", no blanks or repeats
      def self.type_list(value)
        Array(value).flat_map { it.to_s.split(',') }
                    .map { it.strip.downcase.gsub(/[\s-]+/, '_') }.reject(&:empty?).uniq
      end

      # @return [Symbol, nil] entity.provider, else the tag provider
      def entity_provider = TO_SYM.call(entity.provider) || tag_provider

      # @return [String] entity.model, else the tag model
      def entity_model = entity.model || tag_model

      # @deprecated Use HTM::Domain.active
      # @return [HTM::Domain::Active] the profiles of the current namespace, merged
      # @raise [HTM::DomainError] for an unknown or invalid profile
      def active_domain = HTM::Domain.active(self)

      # The entity types to extract in the current namespace: those of its domain
      # (entity.types, when it is set, takes their place), then entity.custom_types
      #
      # @return [Array<String>]
      def entity_types
        own  = entity.types
        base = own.nil? ? HTM::Domain.active(self).type_names : Readers.type_list(own)
        (base + Readers.type_list(entity.custom_types)).uniq
      end

      PROVIDER_READERS.each do |reader, (provider, key, default)|
        define_method(reader) do
          providers.public_send(provider)&.public_send(key) || default
        end
      end
    end
  end
end
