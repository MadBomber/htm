# frozen_string_literal: true

require 'myway_config'
require 'logger'

# Define Config class first to establish superclass
class HTM
  class Config < MywayConfig::Base
  end
end

require_relative 'config/validator'
require_relative 'config/database'
require_relative 'config/builder'

class HTM
  # HTM Configuration using Anyway Config
  #
  # Schema is defined in lib/htm/config/defaults.yml (single source of truth)
  # Configuration uses nested sections for better organization:
  #   - HTM.config.database.host
  #   - HTM.config.embedding.provider
  #   - HTM.config.providers.openai.api_key
  #
  # Configuration sources (lowest to highest priority):
  # 1. Bundled defaults: lib/htm/config/defaults.yml (ships with gem)
  # 2. XDG user config:
  #    - ~/Library/Application Support/htm/htm.yml (macOS only)
  #    - ~/.config/htm/htm.yml (XDG default)
  #    - $XDG_CONFIG_HOME/htm/htm.yml (if XDG_CONFIG_HOME is set)
  # 3. Project config: ./config/htm.yml (environment-specific)
  # 4. Local overrides: ./config/htm.local.yml (gitignored)
  # 5. Environment variables (HTM_*)
  # 6. Explicit values passed to configure block
  #
  # @example Configure with environment variables
  #   export HTM_EMBEDDING__PROVIDER=openai
  #   export HTM_EMBEDDING__MODEL=text-embedding-3-small
  #   export HTM_PROVIDERS__OPENAI__API_KEY=sk-xxx
  #
  # @example Configure with XDG user config (~/.config/htm/htm.yml)
  #   embedding:
  #     provider: lms
  #     model: text-embedding-nomic-embed-text-v1.5
  #   providers:
  #     lms:
  #       url: http://localhost:1234/v1
  #
  # @example Configure with Ruby block
  #   HTM.configure do |config|
  #     config.embedding.provider = :openai
  #     config.embedding.model = 'text-embedding-3-small'
  #   end
  #
  class Config
    include Validator
    include Database
    include Builder

    config_name :htm
    env_prefix :htm
    defaults_path File.expand_path('config/defaults.yml', __dir__)

    # Auto-configure attributes and coercions from defaults.yml schema
    # This replaces manual attr_config and coerce_types declarations
    auto_configure!

    # Custom environment detection: HTM_ENV > RAILS_ENV > RACK_ENV > 'development'
    class << self
      def env
        Anyway::Settings.current_environment ||
          ENV['HTM_ENV'] ||
          ENV['RAILS_ENV'] ||
          ENV['RACK_ENV'] ||
          'development'
      end
    end

    # ==========================================================================
    # Validation
    # ==========================================================================

    # Provider gems that register themselves with RubyLLM when required
    PROVIDER_GEMS = %w[
      ruby_llm/providers/lms
      ruby_llm/providers/apfel
      ruby_llm/providers/claude_code
      ruby_llm/providers/codex
      ruby_llm/providers/copilot
    ].freeze

    # Default embedding dimensions by provider
    DEFAULT_DIMENSIONS = {
      openai: 1536,
      anthropic: 1024,
      gemini: 768,
      azure: 1536,
      lms: 768,
      huggingface: 768,
      openrouter: 1536,
      bedrock: 1536,
      deepseek: 1536
    }.freeze

    # String spellings accepted for nested boolean env vars
    BOOLEAN_STRINGS = {
      'true' => true, '1' => true, 'yes' => true, 'on' => true,
      'false' => false, '0' => false, 'no' => false, 'off' => false
    }.freeze

    on_load :coerce_nested_types, :reconcile_database_config, :validate_config, :setup_defaults

    # ==========================================================================
    # Callable Accessors (not loaded from config sources)
    # ==========================================================================

    attr_accessor :embedding_generator, :tag_extractor, :proposition_extractor, :token_counter, :logger

    # ==========================================================================
    # Instance Methods
    # ==========================================================================

    # ==========================================================================
    # Convenience Accessors (for common nested values)
    # ==========================================================================

    # Embedding convenience accessors
    def embedding_provider
      provider = embedding.provider
      provider.is_a?(Symbol) ? provider : provider&.to_sym
    end

    def embedding_model
      embedding.model
    end

    def embedding_dimensions
      embedding.dimensions.to_i
    end

    def embedding_timeout
      embedding.timeout.to_i
    end

    def max_embedding_dimension
      embedding.max_dimension.to_i
    end

    # Tag convenience accessors
    def tag_provider
      provider = tag.provider
      provider.is_a?(Symbol) ? provider : provider&.to_sym
    end

    def tag_model
      tag.model
    end

    def tag_timeout
      tag.timeout.to_i
    end

    def max_tag_depth
      tag.max_depth.to_i
    end

    # Proposition convenience accessors
    def proposition_provider
      provider = proposition.provider
      provider.is_a?(Symbol) ? provider : provider&.to_sym
    end

    def proposition_model
      proposition.model
    end

    def proposition_timeout
      proposition.timeout.to_i
    end

    def extract_propositions
      proposition.enabled
    end

    # Chunking convenience accessors
    def chunk_size
      chunking.chunk_size.to_i
    end

    def chunk_overlap
      chunking.chunk_overlap.to_i
    end

    # Circuit breaker convenience accessors
    def circuit_breaker_failure_threshold
      circuit_breaker.failure_threshold.to_i
    end

    def circuit_breaker_reset_timeout
      circuit_breaker.reset_timeout.to_i
    end

    def circuit_breaker_half_open_max_calls
      circuit_breaker.half_open_max_calls.to_i
    end

    # Relevance scoring convenience accessors
    def relevance_semantic_weight
      relevance.semantic_weight.to_f
    end

    def relevance_tag_weight
      relevance.tag_weight.to_f
    end

    def relevance_recency_weight
      relevance.recency_weight.to_f
    end

    def relevance_access_weight
      relevance.access_weight.to_f
    end

    def relevance_recency_half_life_hours
      relevance.recency_half_life_hours.to_f
    end

    # Job backend convenience accessor
    def job_backend
      backend = job.backend
      return nil if backend.nil?

      backend.is_a?(Symbol) ? backend : backend.to_sym
    end

    # Service name convenience accessor
    def service_name
      service.name
    end

    # Provider credential convenience accessors
    def openai_api_key
      providers.openai&.api_key
    end

    def openai_organization
      providers.openai&.organization
    end

    def openai_project
      providers.openai&.project
    end

    def anthropic_api_key
      providers.anthropic&.api_key
    end

    def gemini_api_key
      providers.gemini&.api_key
    end

    def azure_api_key
      providers.azure&.api_key
    end

    def azure_endpoint
      providers.azure&.endpoint
    end

    def azure_api_version
      providers.azure&.api_version
    end

    def lms_url
      providers.lms&.url || 'http://localhost:1234/v1'
    end

    def lms_api_key
      providers.lms&.api_key
    end

    def apfel_url
      providers.apfel&.url
    end

    def huggingface_api_key
      providers.huggingface&.api_key
    end

    def openrouter_api_key
      providers.openrouter&.api_key
    end

    def bedrock_access_key
      providers.bedrock&.access_key
    end

    def bedrock_secret_key
      providers.bedrock&.secret_key
    end

    def bedrock_region
      providers.bedrock&.region || 'us-east-1'
    end

    def deepseek_api_key
      providers.deepseek&.api_key
    end

    # ==========================================================================
    # Environment Helpers
    # ==========================================================================

    # NOTE: test?, development?, production? are auto-generated by MywayConfig::Base
    # based on environment keys in defaults.yml

    def environment
      self.class.env
    end

    # ==========================================================================
    # Environment Validation
    # ==========================================================================

    # Returns list of valid environment names from bundled defaults
    # Inherited from MywayConfig::Base - delegates to DefaultsLoader
    #
    # @return [Array<Symbol>] valid environment names (e.g., [:development, :production, :test])
    # Note: valid_environments is inherited from MywayConfig::Base

    # Check if current environment is valid (defined in config)
    #
    # @return [Boolean] true if environment has a config section
    def self.valid_environment?
      MywayConfig::Loaders::DefaultsLoader.valid_environment?(config_name, env)
    end

    # Validate that the current environment is configured
    #
    # @raise [HTM::ConfigurationError] if environment is invalid
    # @return [true] if environment is valid
    def self.validate_environment!
      current = env
      return true if valid_environment?

      valid = valid_environments.join(', ')
      raise HTM::ConfigurationError,
            "Invalid environment '#{current}'. " \
            "Valid environments are: #{valid}. " \
            "Set HTM_ENV to a valid environment or add a '#{current}:' section to your config."
    end

    # Instance method delegates
    def valid_environment?
      self.class.valid_environment?
    end

    def validate_environment!
      self.class.validate_environment!
    end

    # ==========================================================================
    # XDG Config Path Helpers
    # ==========================================================================

    def self.xdg_config_paths
      MywayConfig::Loaders::XdgConfigLoader.config_paths(config_name)
    end

    def self.xdg_config_file
      xdg_home = ENV.fetch('XDG_CONFIG_HOME', nil)
      base = if xdg_home && !xdg_home.empty?
               xdg_home
             else
               File.expand_path('~/.config')
             end
      File.join(base, 'htm', 'htm.yml')
    end

    # Hash keys as Symbols, all the way down
    #
    # @param value [Object]
    # @return [Object]
    def self.symbolize_keys_deep(value)
      return value unless value.is_a?(Hash)

      value.to_h { |k, v| [k.respond_to?(:to_sym) ? k.to_sym : k, symbolize_keys_deep(v)] }
    end

    # Merges the config sources (bundled defaults, XDG file, project file,
    # HTM_* env vars) with every key a Symbol. The env loader yields String
    # keys while the file loaders yield Symbols; merged as-is, "proposition"
    # from one HTM_PROPOSITION__* variable sat beside :proposition from the
    # XDG file and replaced that whole section on assignment.
    #
    # The loaders also run under HTM's environment (HTM_ENV first):
    # myway_config's defaults loader knows only RAILS_ENV and RACK_ENV, so
    # under HTM_ENV=test it handed back the development section.
    #
    # Both fixes are upstream in MadBomber/myway_config#3; drop this override
    # once a myway_config release carries them.
    def load_from_sources(base_config, **)
      source_filter = self.class.configuration_sources
      self.class.with_environment(self.class.env) do
        Anyway.loaders.each do |(id, loader)|
          next if source_filter && !source_filter.include?(id)

          Anyway::Utils.deep_merge!(base_config, self.class.symbolize_keys_deep(loader.call(**)))
        end
      end
      base_config
    end

    # Runs the block with Anyway::Settings.current_environment set to +env+
    #
    # @param env [String]
    # @return [Object] the block's value
    def self.with_environment(env)
      saved = Anyway::Settings.current_environment
      Anyway::Settings.current_environment = env
      yield
    ensure
      Anyway::Settings.current_environment = saved
    end

    def self.active_xdg_config_file
      MywayConfig::Loaders::XdgConfigLoader.find_config_file(config_name)
    end

    # ==========================================================================
    # RubyLLM Helpers
    # ==========================================================================

    # Loads RubyLLM and registers the provider gems that are not built in
    def self.load_ruby_llm!
      require 'ruby_llm'
      PROVIDER_GEMS.each { |path| require path }
    end

    # An OpenAI-compatible base URL ending in /v1, as the lms and apfel providers expect
    #
    # @param url [String] e.g. http://localhost:1234 or http://localhost:1234/v1/
    # @return [String]
    def self.openai_api_base(url)
      base = url.to_s.sub(%r{/+\z}, '')
      base.end_with?('/v1') ? base : "#{base}/v1"
    end

    def configure_ruby_llm(provider = nil)
      self.class.load_ruby_llm!
      provider ||= embedding_provider
      RubyLLM.configure { |config| apply_provider_config(config, provider) }
    end

    def reset_to_defaults
      @embedding_generator = build_default_embedding_generator
      @tag_extractor = build_default_tag_extractor
      @proposition_extractor = build_default_proposition_extractor
      @token_counter = build_default_token_counter
      @logger = build_default_logger
    end

    def validate!
      validate_callables
      validate_logger
    end

    def validate_settings!
      validate_providers
      validate_job_backend
      validate_week_start
      validate_relevance_weights
    end

    private

    # ==========================================================================
    # Type Coercion Callback
    # ==========================================================================

    def coerce_nested_types
      coerce_provider_sections
      coerce_database_integers
      coerce_proposition_enabled
    end

    # Nested env vars (HTM_PROPOSITION__ENABLED=false) arrive as strings;
    # "false" is truthy, so map the common spellings to real booleans.
    def coerce_proposition_enabled
      return unless proposition&.enabled.is_a?(String)
      value = BOOLEAN_STRINGS[proposition.enabled.strip.downcase]
      proposition.enabled = value unless value.nil?
    end

    def coerce_provider_sections
      return unless providers.is_a?(MywayConfig::ConfigSection)
      %i[openai anthropic gemini azure lms apfel huggingface openrouter bedrock deepseek].each do |provider|
        value = providers[provider]
        providers[provider] = MywayConfig::ConfigSection.new(value) if value.is_a?(Hash)
      end
    end

    def coerce_database_integers
      return unless database
      database.port      = database.port.to_i      if database.port && !database.port.is_a?(Integer)
      database.pool_size = database.pool_size.to_i if database.pool_size && !database.pool_size.is_a?(Integer)
      database.timeout   = database.timeout.to_i   if database.timeout && !database.timeout.is_a?(Integer)
    end

    def apply_provider_config(config, provider)
      handler = :"apply_#{provider}_provider_config"
      send(handler, config) if respond_to?(handler, true)
    end

    def apply_openai_provider_config(config)
      config.openai_api_key = openai_api_key     if openai_api_key
      config.openai_organization_id = openai_organization if openai_organization
      config.openai_project_id      = openai_project      if openai_project
    end

    def apply_anthropic_provider_config(config)
      config.anthropic_api_key = anthropic_api_key if anthropic_api_key
    end

    def apply_gemini_provider_config(config)
      config.gemini_api_key = gemini_api_key if gemini_api_key
    end

    def apply_azure_provider_config(config)
      config.azure_api_key     = azure_api_key     if azure_api_key && config.respond_to?(:azure_api_key=)
      config.azure_api_base    = azure_endpoint    if azure_endpoint
      config.azure_api_version = azure_api_version if azure_api_version && config.respond_to?(:azure_api_version=)
    end

    def apply_lms_provider_config(config)
      config.lms_api_base = self.class.openai_api_base(lms_url)
      config.lms_api_key  = lms_api_key if lms_api_key
    end

    def apply_apfel_provider_config(config)
      config.apfel_api_base = self.class.openai_api_base(apfel_url) if apfel_url
    end

    def apply_huggingface_provider_config(config)
      config.huggingface_api_key = huggingface_api_key if huggingface_api_key && config.respond_to?(:huggingface_api_key=)
    end

    def apply_openrouter_provider_config(config)
      config.openrouter_api_key = openrouter_api_key if openrouter_api_key && config.respond_to?(:openrouter_api_key=)
    end

    def apply_bedrock_provider_config(config)
      config.bedrock_api_key    = bedrock_access_key if bedrock_access_key && config.respond_to?(:bedrock_api_key=)
      config.bedrock_secret_key = bedrock_secret_key if bedrock_secret_key && config.respond_to?(:bedrock_secret_key=)
      config.bedrock_region     = bedrock_region     if bedrock_region && config.respond_to?(:bedrock_region=)
    end

    def apply_deepseek_provider_config(config)
      config.deepseek_api_key = deepseek_api_key if deepseek_api_key && config.respond_to?(:deepseek_api_key=)
    end

    # ==========================================================================
    # Setup Defaults Callback
    # ==========================================================================

    def setup_defaults
      job.backend = detect_job_backend if job_backend.nil?
      @logger ||= build_default_logger
      @embedding_generator ||= build_default_embedding_generator
      @tag_extractor ||= build_default_tag_extractor
      @proposition_extractor ||= build_default_proposition_extractor
      @token_counter = build_default_token_counter if @token_counter.nil?
    end

    def detect_job_backend
      return :inline if test?
      return :active_job if defined?(ActiveJob)
      return :sidekiq if defined?(Sidekiq)

      :fiber
    end
  end
end

# myway_config provides DefaultsLoader and XdgConfigLoader automatically
# Loaders are registered when MywayConfig.setup! is called (happens on require)
