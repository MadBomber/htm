# frozen_string_literal: true

require_relative '../namespace'

class HTM
  class Config
    # Checks on loaded settings (providers, job backend, week start,
    # relevance weights, vector search) and on the callables set in Ruby
    module Validator
      SUPPORTED_PROVIDERS = %i[
        openai anthropic gemini azure lms apfel
        claude_code codex copilot
        huggingface openrouter bedrock deepseek
      ].freeze

      SUPPORTED_JOB_BACKENDS = %i[active_job sidekiq inline thread fiber].freeze
      SUPPORTED_PERMANENT_FAILURES = %i[log fail].freeze
      SUPPORTED_WEEK_STARTS = %i[sunday monday].freeze
      SUPPORTED_ENTITY_RESOLUTIONS = %i[exact fuzzy auto].freeze
      SUPPORTED_PROPOSITION_TAG_MODES = %i[each batch inherit].freeze
      SUPPORTED_WRITE_GATE_MODES = %i[off warn strict].freeze
      SUPPORTED_TAG_MODES = %i[free controlled mixed].freeze

      # The values pgvector accepts for hnsw.ef_search
      HNSW_EF_SEARCH_RANGE = (1..1000)

      # Diversity compares every pair of candidates, so they are bounded
      MAX_RERANK_CANDIDATES = 200

      # Settings that must be callable
      CALLABLES = %i[
        embedding_generator tag_extractor proposition_extractor entity_extractor entity_disambiguator token_counter
      ].freeze

      # Those that may be left unset
      OPTIONAL_CALLABLES = %i[reranker reserved_tag_prefixes prompt_text_filter].freeze

      # The error for a value outside its allowed choices
      #
      # @param name [#to_s] setting name for the message
      # @param value [Object]
      # @param choices [Array<Symbol>]
      # @return [String, nil] the message, or nil when value is allowed
      def self.choice_error(name, value, choices)
        return if choices.include?(value)

        "#{name} must be one of: #{choices.join(', ')} (got #{value.inspect})"
      end

      # @param object [Object]
      # @param messages [Array<Symbol>]
      # @return [Boolean] whether object has a public method for every message
      def self.implements?(object, *messages)
        messages.each { object.public_method(it) }
        true
      rescue NameError
        false
      end

      def validate_config
        validate_providers
        validate_job_settings
        validate_general_settings
        validate_relevance_weights
        validate_entity_resolution
        validate_domain
        validate_tag_mode
        validate_write_gate
        validate_enrichment_settings
        validate_search_settings
      end

      def validate_general_settings
        validate_week_start
        validate_namespace
      end

      def validate_enrichment_settings
        validate_dedup
        validate_tag_sample_share
        HTM::ReservedTags.build(tag_reserved_prefixes)
        validate_proposition_tag_mode
      end

      def validate_search_settings
        validate_relationship_walk
        validate_rerank
        validate_hnsw_ef_search
      end

      def validate_hnsw_ef_search
        size = database.hnsw_ef_search
        return if size.nil? || HNSW_EF_SEARCH_RANGE.cover?(size.to_i)

        raise_validation_error("database.hnsw_ef_search must be between 1 and 1000 (got #{size})")
      end

      def validate_providers
        validate_provider(:embedding_provider, embedding_provider)
        validate_provider(:tag_provider, tag_provider)
        validate_provider(:proposition_provider, proposition_provider)
        validate_provider(:entity_provider, entity_provider)
      end

      def validate_provider(name, value)
        validate_choice(name, value, SUPPORTED_PROVIDERS) unless value.nil?
      end

      def validate_job_settings
        validate_job_backend
        validate_permanent_failures
      end

      def validate_job_backend
        backend = job_backend
        validate_choice('job.backend', backend, SUPPORTED_JOB_BACKENDS) if backend
      end

      def validate_permanent_failures
        validate_choice('job.permanent_failures', job_permanent_failures, SUPPORTED_PERMANENT_FAILURES)
      end

      def validate_namespace
        HTM::Namespace.name!(namespace)
      end

      def validate_week_start
        validate_choice(:week_start, week_start, SUPPORTED_WEEK_STARTS)
      end

      def validate_entity_resolution
        validate_choice('entity.resolution', entity_resolution, SUPPORTED_ENTITY_RESOLUTIONS)
      end

      # Reads the profiles of every configured domain, so a mistake is reported here and not in a background job
      #
      # @raise [HTM::DomainError] for an unknown or invalid profile
      # @raise [HTM::ValidationError] for an invalid namespace
      def validate_domain
        domain_namespaces.each_key { HTM::Namespace.name!(it) }
        configured_domains
      end

      # @return [Array<HTM::Domain::Active>] of domain.profiles, then of each entry of domain.namespaces
      def configured_domains
        [domain_profiles, *domain_namespaces.values].map { HTM::Domain.merged(it, path: domain_path) }
      end

      # A tag mode that needs a vocabulary does nothing when no configured domain has one. A namespace
      # whose domain has none is tagged freely (HTM::TagVocabulary.enabled?).
      def validate_tag_mode
        mode = tag_mode
        validate_choice('tag.mode', mode, SUPPORTED_TAG_MODES)
        return if mode == :free

        if configured_domains.all? { it.tag_sources.empty? }
          raise_validation_error("tag.mode #{mode} needs an active domain profile with a tag_vocabulary (see domain.profiles)")
        end
        limit = tag_candidate_limit
        raise_validation_error("tag.candidate_limit must be a positive whole number (got #{limit})") unless limit.positive?
      end

      def validate_write_gate
        validate_choice('write_gate.mode', write_gate_mode, SUPPORTED_WRITE_GATE_MODES)
        threshold = write_gate_noise_threshold
        raise_validation_error("write_gate.noise_threshold must be between 0 and 1 (got #{threshold})") unless (0.0..1.0).cover?(threshold)

        write_gate_ignore_patterns
      rescue RegexpError => e
        raise_validation_error("write_gate.ignore_patterns holds an invalid regular expression (#{e.message})")
      end

      def validate_dedup
        distance = dedup_max_distance
        return if (0.0..1.0).cover?(distance)

        raise_validation_error("dedup.max_distance must be between 0 and 1 (got #{distance})")
      end

      def validate_tag_sample_share
        share = tag_max_sample_share
        return if (0.0..1.0).cover?(share)

        raise_validation_error("tag.max_sample_share must be between 0 and 1 (got #{share})")
      end

      def validate_proposition_tag_mode
        validate_choice('proposition.tag_mode', proposition_tag_mode, SUPPORTED_PROPOSITION_TAG_MODES)
      end

      def validate_profile_limits
        { 'profile.max_entries' => profile_max_entries, 'profile.max_entry_length' => profile_max_entry_length }.each do |name, value|
          raise_validation_error("#{name} must be a positive whole number (got #{value})") unless value.positive?
        end
      end

      def validate_relationship_walk
        { 'seed_limit' => relationship_seed_limit, 'max_neighbors_per_seed' => relationship_max_neighbors_per_seed }.each do |name, value|
          raise_validation_error("relationships.#{name} must be a positive whole number (got #{value})") unless value.positive?
        end

        similarity = relationship_seed_min_similarity
        return if (0.0..1.0).cover?(similarity)

        raise_validation_error("relationships.seed_min_similarity must be between 0 and 1 (got #{similarity})")
      end

      def validate_rerank
        unless (1..MAX_RERANK_CANDIDATES).cover?(rerank_candidates)
          raise_validation_error("rerank.candidates must be from 1 to #{MAX_RERANK_CANDIDATES} (got #{rerank_candidates})")
        end
        raise_validation_error("rerank.diversity must be from 0 to 1 (got #{rerank_diversity})") unless (0.0..1.0).cover?(rerank_diversity)

        { 'max_adjustment' => rerank_max_adjustment, 'recency_weight' => rerank_recency_weight,
          'restated_weight' => rerank_restated_weight, 'confidence_weight' => rerank_confidence_weight }.each do |name, value|
          raise_validation_error("rerank.#{name} must be 0 or more (got #{value})") if value.negative?
        end
      end

      def validate_relevance_weights
        total = relevance_semantic_weight + relevance_tag_weight +
                relevance_recency_weight + relevance_access_weight + relevance_restated_weight

        return if (0.99..1.01).cover?(total)

        raise_validation_error("relevance weights must sum to 1.0 (got #{total})")
      end

      def validate_callables
        [*CALLABLES, *OPTIONAL_CALLABLES].each { validate_callable(it) }
      end

      def validate_callable(name)
        value = public_send(name)
        return if Validator.implements?(value, :call) || (value.nil? && OPTIONAL_CALLABLES.include?(name))

        raise HTM::ValidationError, "#{name} must be callable"
      end

      def validate_logger
        return if Validator.implements?(logger, :info, :warn, :error)

        raise HTM::ValidationError, "logger must respond to :info, :warn, and :error"
      end

      private

      def validate_choice(name, value, choices)
        message = Validator.choice_error(name, value, choices)
        raise_validation_error(message) if message
      end
    end
  end
end
