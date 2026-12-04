# frozen_string_literal: true

require_relative 'errors'

class HTM
  # Proposition Service - Extracts atomic factual propositions from text
  #
  # This service breaks complex text into simple, self-contained factual
  # statements that can be stored as independent memory nodes. Each proposition:
  # - Expresses a single fact
  # - Is understandable without context
  # - Uses full names, not pronouns
  # - Includes relevant dates/qualifiers
  # - Contains one subject-predicate relationship
  #
  # The actual LLM call is delegated to HTM.configuration.proposition_extractor
  #
  # @example
  #   propositions = HTM::PropositionService.extract(
  #     "In 1969, Neil Armstrong became the first person to walk on the Moon during Apollo 11."
  #   )
  #   # => ["Neil Armstrong was an astronaut.",
  #   #     "Neil Armstrong walked on the Moon in 1969.",
  #   #     "Neil Armstrong was the first person to walk on the Moon.",
  #   #     "Neil Armstrong walked on the Moon during the Apollo 11 mission.",
  #   #     "The Apollo 11 mission occurred in 1969."]
  #
  class PropositionService
    # Patterns that indicate meta-responses (LLM asking for input instead of extracting)
    META_RESPONSE_PATTERNS = [
      /please provide/i,
      /provide the text/i,
      /provide me with/i,
      /I need the text/i,
      /I am ready/i,
      /waiting for/i,
      /send me the/i,
      /what text would you/i,
      /what would you like/i,
      /cannot extract.*without/i,
      /no text provided/i
    ].freeze

    extend HTM::CircuitBreaker::Guarded

    # Extract propositions from text content
    #
    # @param content [String] Text to analyze
    # @return [Array<String>] Array of atomic propositions
    # @raise [CircuitBreakerOpenError] If circuit breaker is open
    # @raise [PropositionError] If extraction fails
    #
    def self.extract(content)
      # Use circuit breaker to protect against cascading failures
      raw_propositions = circuit_breaker.call do
        HTM.configuration.proposition_extractor.call(content)
      end

      # Parse response (may be string or array)
      parsed_propositions = parse_propositions(raw_propositions)

      # Validate and filter propositions
      validate_and_filter_propositions(parsed_propositions)
    rescue HTM::CircuitBreakerOpenError, HTM::PropositionError
      raise
    rescue StandardError => e
      HTM.logger.error "PropositionService: Failed to extract propositions: #{e.message}"
      raise HTM::PropositionError, "Proposition extraction failed: #{e.message}"
    end

    # Parse proposition response (handles string or array input)
    #
    # @param raw_propositions [String, Array] Raw response from extractor
    # @return [Array<String>] Parsed proposition strings
    #
    def self.parse_propositions(raw_propositions)
      case raw_propositions
      when Array
        # Already an array, return as-is
        raw_propositions.map(&:to_s).map(&:strip).reject(&:empty?)
      when String
        # String response - split by newlines, remove list markers
        raw_propositions
          .split("\n")
          .map(&:strip)
          .map { |line| line.sub(/^[-*•]\s*/, '') } # Remove bullet points
          .map { |line| line.sub(/^\d+\.\s*/, '') } # Remove numbered lists
          .map(&:strip)
          .reject(&:empty?)
      else
        raise HTM::PropositionError, "Proposition response must be Array or String, got #{raw_propositions.class}"
      end
    end

    # Get minimum character length from config
    #
    # @return [Integer] Minimum character count for valid propositions
    #
    def self.min_length
      HTM.config.proposition.min_length || 10
    rescue
      10
    end

    # Get maximum character length from config
    #
    # @return [Integer] Maximum character count for valid propositions
    #
    def self.max_length
      HTM.config.proposition.max_length || 1000
    rescue
      1000
    end

    # Get minimum words from config
    #
    # @return [Integer] Minimum word count for valid propositions
    #
    def self.min_words
      HTM.config.proposition.min_words || 3
    rescue
      3
    end

    # Check if proposition is a meta-response (LLM asking for input)
    #
    # @param proposition [String] Proposition to check
    # @return [Boolean] True if it's a meta-response
    #
    def self.meta_response?(proposition)
      META_RESPONSE_PATTERNS.any? { |pattern| proposition.match?(pattern) }
    end

    # How each logged rejection is reported: [log level, message builder]
    REJECTION_LOGS = {
      too_long: [:warn, ->(text) { "Proposition too long, skipping: #{text[0..50]}..." }],
      few_words: [:debug, ->(text) { "Proposition too short (#{text.split.size} words), skipping: #{text}" }],
      meta_response: [:warn, ->(text) { "Filtered meta-response: #{text[0..50]}..." }]
    }.freeze

    # Validate and filter propositions
    #
    # @param propositions [Array<String>] Parsed propositions
    # @return [Array<String>] Valid propositions only
    #
    def self.validate_and_filter_propositions(propositions)
      propositions.select { keep_proposition?(it) }.uniq
    end

    # Decide whether to keep a proposition, logging why it is dropped
    #
    # @param proposition [String] Proposition to check
    # @return [Boolean] True if the proposition is valid
    #
    def self.keep_proposition?(proposition)
      reason = rejection_reason(proposition) or return true

      level, message = REJECTION_LOGS[reason]
      HTM.logger.public_send(level, "PropositionService: #{message.call(proposition)}") if level
      false
    end

    # Why a proposition is not valid
    #
    # @param proposition [String] Proposition to check
    # @return [Symbol, nil] :too_short, :too_long, :no_words, :few_words,
    #   :meta_response, or nil when the proposition is valid
    #
    def self.rejection_reason(proposition)
      length = proposition.length
      return :too_short if length < min_length
      return :too_long if length > max_length
      return :no_words unless proposition.match?(/[a-zA-Z]{3,}/)
      return :few_words if proposition.split.size < min_words

      :meta_response if meta_response?(proposition)
    end

    # Validate single proposition
    #
    # @param proposition [String] Proposition to validate
    # @return [Boolean] True if valid
    #
    def self.valid_proposition?(proposition)
      proposition.is_a?(String) && rejection_reason(proposition).nil?
    end
  end
end
