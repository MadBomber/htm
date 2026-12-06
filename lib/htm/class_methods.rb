# frozen_string_literal: true

# HTM class-level API: the configuration singleton, environment checks, and
# entry points to the embedding, tag, proposition, entity and token-counting services
# configured on it.
class HTM
  class << self
    # Get current configuration (singleton)
    #
    # @return [HTM::Config]
    #
    def config
      @config ||= Config.new
    end

    # Alias for backward compatibility
    alias configuration config

    # Configure HTM
    #
    # @yield [config] Configuration object
    # @yieldparam config [HTM::Config]
    #
    # @example Custom configuration
    #   HTM.configure do |config|
    #     config.embedding_generator = ->(text) { MyEmbedder.embed(text) }
    #     config.tag_extractor = ->(text, ontology) { MyTagger.extract(text, ontology) }
    #   end
    #
    # @example Default configuration
    #   HTM.configure  # Uses RubyLLM defaults
    #
    def configure
      yield(config) if block_given?
      config.validate!
      config
    end

    # Reset configuration to defaults
    def reset_configuration!
      @config = nil
    end

    # Get current environment
    #
    # @return [String] Current environment name
    #
    def env
      Config.env
    end

    # Check if running in test environment
    #
    # @return [Boolean]
    #
    def test?
      env == 'test'
    end

    # Check if running in development environment
    #
    # @return [Boolean]
    #
    def development?
      env == 'development'
    end

    # Check if running in production environment
    #
    # @return [Boolean]
    #
    def production?
      env == 'production'
    end

    # Generate embedding using EmbeddingService
    #
    # @param text [String] Text to embed
    # @return [Array<Float>] Embedding vector as returned by the provider
    #
    def embed(text)
      result = HTM::EmbeddingService.generate(text)
      result[:embedding]
    end

    # Extract tags using TagService
    #
    # @param text [String] Text to analyze
    # @param existing_ontology [Array<String>] Sample of existing tags for context
    # @return [Array<String>] Extracted and validated tag names
    #
    def extract_tags(text, existing_ontology: [])
      HTM::TagService.extract(text, existing_ontology: existing_ontology)
    end

    # System prompt telling a robot how to use HTM as its long-term memory
    #
    # @param robot_name [String, nil] The robot's name
    # @param user [String, nil] The person the robot works with (default: $USER)
    # @param channel [Symbol] :api (Ruby) or :mcp (adds the MCP tool guidance)
    # @return [String]
    # @see HTM::StartupPrompt
    #
    def startup_prompt(robot_name: nil, user: ENV.fetch('USER', nil), channel: :api)
      HTM::StartupPrompt.render(robot_name:, user:, channel:)
    end

    # Extract propositions using PropositionService
    #
    # @param text [String] Text to analyze
    # @return [Array<String>] Extracted atomic propositions
    #
    def extract_propositions(text)
      HTM::PropositionService.extract(text)
    end

    # Extract named entity mentions using EntityService (nothing is stored)
    #
    # @param text [String] Text to analyze
    # @param existing_entities [Hash{String => Array<String>}] Known entity names by type, for context
    # @return [Array<Hash>] { text:, type:, canonical_name:, confidence:, start_offset:, end_offset: }
    #
    def extract_entities(text, existing_entities: {})
      HTM::EntityService.extract(text, existing_entities:)
    end

    # Count tokens using configured counter
    #
    # @param text [String] Text to count tokens for
    # @return [Integer] Token count
    #
    def count_tokens(text)
      config.token_counter.call(text)
    rescue StandardError => e
      raise HTM::ValidationError, "Token counting failed: #{e.message}"
    end

    # Get configured logger
    #
    # @return [Logger] Configured logger instance
    #
    def logger
      config.logger
    end
  end
end
