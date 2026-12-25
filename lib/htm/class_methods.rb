# frozen_string_literal: true

# HTM class-level API: the configuration singleton, environment checks, and
# entry points to the embedding, tag, proposition, entity and token-counting services
# configured on it.
class HTM
  class << self
    extend Forwardable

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

    # @!method with_namespace(name)
    #   Run the block in a namespace, for code that uses the models or the
    #   background teams directly. An HTM instance keeps to its own.
    #   @param name [String]
    #   @return [Object] what the block returns
    #   @raise [HTM::ValidationError] for an invalid name
    #   @example Run the maintenance teams over every namespace
    #     HTM.namespaces.each_key { |name| HTM.with_namespace(name) { HTM::Robots.supervisor.cycle } }
    def_delegator 'HTM::Namespace', :enter, :with_namespace

    # @!method namespaces
    #   @return [Hash{String => Integer}] every namespace in use and its number of active nodes
    def_delegator 'HTM::Namespace', :counts, :namespaces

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
    # @param role [Symbol] :document (default) for text that is stored or
    #   compared with stored text, :query for text searched for; it decides the
    #   prefix a model may need (embedding.document_prefix, embedding.query_prefix)
    # @return [Array<Float>] Embedding vector as returned by the provider
    #
    def embed(text, role: :document)
      result = HTM::EmbeddingService.generate(text, role:)
      result[:embedding]
    end

    # Embedding of a text to search for, comparable with the stored embeddings
    #
    # @param text [String] The query
    # @return [Array<Float>] Embedding vector as returned by the provider
    #
    def embed_query(text) = embed(text, role: :query)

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

    # Extract propositions using PropositionService (nothing is stored)
    #
    # @param text [String] Text to analyze
    # @param context [Hash] What is known about the text, all optional:
    #   preceding_context: (the text just before it, e.g. the earlier turns of
    #   a conversation; used to resolve references only), observed_on: (the
    #   date it is from; relative time phrases are rewritten from it),
    #   speaker: (who said it), existing: (propositions already stored)
    # @return [Array<String>] Extracted atomic propositions
    #
    # @example A conversation turn, with the turns before it
    #   HTM.extract_propositions("We did that yesterday, it broke the export.",
    #                            preceding_context: "Assistant: You could move the invoices to the new API.",
    #                            observed_on: Date.new(2026, 12, 15), speaker: "user")
    #
    def extract_propositions(text, **context)
      HTM::PropositionService.extract(text, context:)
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
