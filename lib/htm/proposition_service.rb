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
  # The actual LLM call is delegated to HTM.configuration.proposition_extractor.
  # An extractor that takes a second argument is also given the context of
  # the text (see HTM::PropositionContext): what precedes it, the date it is
  # from, who said it and the propositions already stored.
  #
  # A proposition that begins with a "[speaker: NAME]" marker was said by
  # NAME in a conversation; .extract_attributed returns the speaker beside
  # the text, .extract returns the text alone.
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

    # A proposition and who said it
    #
    # @!attribute text [String] the proposition, without its speaker marker
    # @!attribute speaker [String, nil] who said it (lowercase), nil when unknown
    Proposition = Data.define(:text, :speaker)

    # The marker an extractor puts before a proposition taken from a
    # conversation: "[speaker: user] The user said ..."
    SPEAKER_MARKER = /\A\[speaker:([^\]\n]*)\]\s*/i

    # Speaker names that mean nobody was named
    NO_SPEAKER = ['', 'none', 'unknown', 'n/a', '(none)', '(unknown)'].freeze

    extend HTM::CircuitBreaker::Guarded

    # Extract propositions from text content
    #
    # @param content [String] Text to analyze
    # @param context [Hash] What is known about the text (see .extract_attributed)
    # @return [Array<String>] Array of atomic propositions
    # @raise [CircuitBreakerOpenError] If circuit breaker is open
    # @raise [PropositionError] If extraction fails
    #
    def self.extract(content, context: {}) = extract_attributed(content, context:).map(&:text)

    # Extract propositions from text content, each with its speaker
    #
    # @param content [String] Text to analyze
    # @param context [Hash] What is known about the text, all optional:
    #   preceding_context: [String] the text just before it, observed_on:
    #   [Time, Date, String] the date it is from, speaker: [String] who said
    #   it, existing: [Array<String>] propositions already stored
    # @return [Array<Proposition>] valid propositions, one per distinct text;
    #   a proposition with no marker of its own takes the context's speaker
    # @raise [CircuitBreakerOpenError] If circuit breaker is open
    # @raise [PropositionError] If extraction fails
    #
    def self.extract_attributed(content, context: {})
      # Use circuit breaker to protect against cascading failures
      raw_propositions = circuit_breaker.call do
        call_extractor(HTM.configuration.proposition_extractor, content, context)
      end

      attribute_all(parse_propositions(raw_propositions), default_speaker: context_speaker(context))
    rescue HTM::CircuitBreakerOpenError, HTM::PropositionError
      raise
    rescue StandardError => e
      HTM.logger.error "PropositionService: Failed to extract propositions: #{e.message}"
      raise HTM::PropositionError, "Proposition extraction failed: #{e.message}"
    end

    # Call +extractor+ with the content, and with the context when it takes one
    #
    # @param extractor [#call] takes (content) or (content, context)
    # @param content [String]
    # @param context [Hash]
    # @return [String, Array] the extractor's reply
    #
    def self.call_extractor(extractor, content, context)
      takes_context?(extractor) ? extractor.call(content, context) : extractor.call(content)
    end

    # True when +extractor+ accepts a second positional argument. A custom
    # extractor written as ->(text) { ... } does not, and is not given one.
    #
    # @param extractor [Proc, Method, #call]
    # @return [Boolean]
    #
    def self.takes_context?(extractor)
      callable = extractor.respond_to?(:parameters) ? extractor : extractor.method(:call)
      kinds = callable.parameters.map(&:first)
      kinds.include?(:rest) || kinds.count { %i[req opt].include?(it) } >= 2
    end

    # The speaker a context names
    #
    # @param context [Hash, nil] speaker: under a Symbol or String key
    # @return [String, nil]
    #
    def self.context_speaker(context)
      given = context.to_h
      normalize_speaker(given[:speaker] || given['speaker'])
    end

    # A speaker's name as it is stored: trimmed and lowercase, so that
    # "User" and "user" filter alike
    #
    # @param name [String, Symbol, nil]
    # @return [String, nil] nil when no speaker is named
    #
    def self.normalize_speaker(name)
      speaker = name.to_s.strip.downcase
      speaker unless NO_SPEAKER.include?(speaker)
    end

    # Split a proposition line into its text and its speaker
    #
    # @param line [String] a proposition, with or without a speaker marker
    # @param default_speaker [String, nil] the speaker of a line without a marker
    # @return [Proposition]
    #
    def self.attribute(line, default_speaker: nil)
      marker = line.match(SPEAKER_MARKER) or return Proposition.new(text: line.strip, speaker: default_speaker)

      Proposition.new(text: marker.post_match.strip, speaker: normalize_speaker(marker[1]) || default_speaker)
    end

    # Attribute each parsed line, then keep the valid, distinct propositions
    #
    # @param lines [Array<String>] parsed proposition lines
    # @param default_speaker [String, nil] the speaker of lines without a marker
    # @return [Array<Proposition>] the first proposition of each distinct text
    #
    def self.attribute_all(lines, default_speaker: nil)
      lines.map { attribute(it, default_speaker:) }.select { keep_proposition?(it.text) }.uniq(&:text)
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
