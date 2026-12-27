# frozen_string_literal: true

require 'json'
require_relative 'errors'
require_relative 'entity_text'

class HTM
  # Entity Service - finds the named entities in a text
  #
  # This service wraps the configured entity extractor and provides:
  # - Response parsing (JSON text, with or without a code fence, an Array of
  #   Hashes, or a Hash with an "entities" list)
  # - Validation (configured types only, usable names, min_confidence; no
  #   pronouns or bare generic references such as "she" or "the company";
  #   no mention whose surface text the content does not have)
  # - Name normalization (Unicode NFC, whitespace; see HTM::EntityText)
  # - Character offsets, found here by locating each surface text in the
  #   content (the extractor is never asked for them)
  # - Circuit breaker protection for external LLM failures
  #
  # The actual LLM call is delegated to HTM.configuration.entity_extractor,
  # called with the text and the known entity names by type. Each mention it
  # returns needs "text" (the entity as written), "type" and
  # "canonical_name"; "confidence" is optional.
  #
  # @example
  #   HTM::EntityService.extract("Dr. Chen joined Acme Corp in Berlin.")
  #   # => [{ text: "Dr. Chen", type: "person", canonical_name: "Alice Chen",
  #   #       confidence: 0.9, start_offset: 0, end_offset: 8 }, ...]
  #
  class EntityService
    extend HTM::CircuitBreaker::Guarded

    # Keys an extractor may use for a mention's canonical name, then its surface text
    NAME_KEYS = %w[canonical_name name text].freeze
    TEXT_KEYS = %w[text surface_text canonical_name name].freeze

    # Finds the JSON in an extractor's text reply
    module Reply
      # A ``` fence around a reply, with its optional language tag
      CODE_FENCE = /\A```[a-zA-Z]*\s*|\s*```\z/
      # What .bracketed reads a reply as: JSON strings and brackets
      JSON_TOKEN = /"(?:\\.|[^"\\])*"|[\[\]{}]/
      # How each bracket changes the nesting depth
      BRACKET_DEPTH = { '[' => 1, '{' => 1, ']' => -1, '}' => -1 }.freeze
      # Opening brackets of a reply .candidates tries
      MAX_CANDIDATES = 50

      module_function

      # Parse the JSON in an LLM reply: bare, inside a code fence, or
      # surrounded by prose (which may itself hold brackets). Of the
      # bracketed parts that are JSON, the first that can hold mentions
      # wins over one that cannot ("[1]").
      #
      # @param text [String]
      # @return [Array, Hash] [] for a blank reply
      # @raise [EntityError] when the reply holds no JSON
      #
      def parse(text)
        body = text.strip.gsub(CODE_FENCE, '')
        return [] if body.empty?

        parsed = candidates(body).filter_map { json(it) }
        parsed.find { holds_mentions?(it) } || parsed.first || raise(HTM::EntityError, "Entity response is not JSON: #{body[0, 100]}")
      end

      # @param text [String]
      # @return [Array, Hash, nil] the text parsed as JSON; nil when it is
      #   not JSON, or not a list or an object
      #
      def json(text)
        JSON.parse(text).then { it if it.is_a?(Array) || it.is_a?(Hash) }
      rescue JSON::ParserError
        nil
      end

      # @param parsed [Array, Hash]
      # @return [Boolean] whether it is an object, or a list with an object in it
      #
      def holds_mentions?(parsed) = parsed.is_a?(Hash) || parsed.grep(Hash).any?

      # The parts of a reply that may be its JSON: from each "[" or "{"
      # (the first MAX_CANDIDATES of them) to the bracket closing it; the
      # whole reply when no bracket is closed
      #
      # @param body [String]
      # @return [Array<String>] in the order they start
      #
      def candidates(body)
        starts = body.enum_for(:scan, /[\[{]/).map { Regexp.last_match.begin(0) }
        found  = starts.first(MAX_CANDIDATES).filter_map { bracketed(body[it..]) }
        found.empty? ? [body] : found
      end

      # The start of a text up to the bracket that closes its first one,
      # brackets inside JSON strings not counted
      #
      # @param text [String] starting with "[" or "{"
      # @return [String, nil] nil when the bracket is never closed
      #
      def bracketed(text)
        depth = 0
        text.scan(JSON_TOKEN) do |token|
          depth += BRACKET_DEPTH.fetch(token, 0)
          return text[0, Regexp.last_match.end(0)] if depth.zero?
        end
        nil
      end
    end

    class << self
      # Extract entity mentions with validation and processing
      #
      # @param content [String] Text to analyze
      # @param existing_entities [Hash{String => Array<String>}] known entity
      #   names by type, for the extractor to reuse
      # @return [Array<Hash>] mentions: { text:, type:, canonical_name:,
      #   confidence:, start_offset:, end_offset: } (confidence may be nil)
      # @raise [CircuitBreakerOpenError] If circuit breaker is open
      # @raise [EntityError] If extraction fails
      #
      def extract(content, existing_entities: {})
        failing_as(HTM::EntityError, 'Entity extraction failed') do
          HTM::Domain::Assignments.keep do
            raw = circuit_breaker.call { HTM.configuration.entity_extractor.call(content, existing_entities) }
            validate_and_filter(parse_entities(raw), content:)
          end
        end
      end

      # Parse an extractor response into raw mention Hashes
      #
      # @param raw [String, Array, Hash, nil] JSON text, a list of mentions,
      #   or a Hash holding the list under "entities"
      # @return [Array<Hash>] String-keyed; items that are not Hashes are dropped
      # @raise [EntityError] for any other response, or text that is not JSON
      #
      def parse_entities(raw)
        case raw
        when nil    then []
        when String then parse_entities(Reply.parse(raw))
        when Hash   then parse_entities(mention_list(raw.transform_keys(&:to_s)))
        when Array  then raw.grep(Hash).map { it.transform_keys(&:to_s) }
        else raise HTM::EntityError, "Entity response must be Array, Hash or String, got #{raw.class}"
        end
      end

      # The mentions in a reply that is a JSON object: its "entities" list,
      # or the object itself when it is one mention given alone
      #
      # @param reply [Hash] String-keyed
      # @return [Array] [] for an object that is neither
      #
      def mention_list(reply)
        reply.fetch('entities') { reply.keys.intersect?(TEXT_KEYS) ? [reply] : [] }
      end

      # Normalize the parsed mentions, drop the invalid ones (logging why),
      # remove repeats and locate each in the content. A mention whose
      # surface text the content does not have was made up by the
      # extractor and is dropped.
      #
      # @param mentions [Array<Hash>] String-keyed raw mentions
      # @param content [String, nil] the text they came from; without it
      #   nothing is located and every valid mention is kept
      # @return [Array<Hash>] see .extract
      #
      def validate_and_filter(mentions, content: nil)
        valid = HTM::Domain::Assignments.keep { mentions.filter_map { accepted(normalize(it)) } }
        valid.uniq { it.values_at(:type, :canonical_name, :text).map(&:downcase) }.filter_map { located(it, content) }
      end

      # A mention with the offsets of its surface text in the content
      # (HTM::EntityText.locate: whole words, whatever the case, the
      # spacing and the Unicode normalization form)
      #
      # @param mention [Hash] a normalized mention
      # @param content [String, nil]
      # @return [Hash, nil] nil, logging it, when a given content does not have the text
      #
      def located(mention, content)
        text    = mention[:text]
        offsets = HTM::EntityText.locate(content, text)
        return mention.merge(offsets) if offsets[:start_offset] || content.nil?

        HTM.logger.debug "EntityService: surface text is not in the content, skipping: #{text[0, 60].inspect}"
        nil
      end

      # A raw mention with its names and type normalized
      #
      # @param mention [Hash] String-keyed
      # @return [Hash] { text:, type:, canonical_name:, confidence: }
      #
      def normalize(mention)
        name = HTM::EntityText.normalize_name(first_present(mention, NAME_KEYS))
        text = HTM::EntityText.normalize_name(first_present(mention, TEXT_KEYS))
        { text: text.empty? ? name : text, type: HTM::EntityText.normalize_type(mention['type']),
          canonical_name: name, confidence: confidence_of(mention['confidence']) }
      end

      # The first value among +keys+ that is not blank
      #
      # @param mention [Hash] String-keyed
      # @param keys [Array<String>]
      # @return [String] '' when every one is blank
      #
      def first_present(mention, keys)
        mention.values_at(*keys).map(&:to_s).find { !it.strip.empty? } || ''
      end

      # A confidence as a Float between 0 and 1
      #
      # @param value [Object] a number, numeric text, or anything else
      # @return [Float, nil] nil when it is not a number
      #
      def confidence_of(value)
        Float(value).clamp(0.0, 1.0)
      rescue ArgumentError, TypeError
        nil
      end

      # Return a mention if it is valid; otherwise log why and return nil
      #
      # @param mention [Hash] a normalized mention
      # @return [Hash, nil]
      #
      def accepted(mention)
        problem = mention_problem(mention) or return mention

        HTM.logger.debug "EntityService: #{problem}, skipping: #{mention[:canonical_name][0, 60].inspect}"
        nil
      end

      # Describe what is wrong with a normalized mention
      #
      # @param mention [Hash]
      # @param config [HTM::Config] gives the allowed types and min_confidence
      # @return [String, nil] The problem, or nil when the mention is valid
      #
      def mention_problem(mention, config = HTM.config)
        text, type, name, confidence = mention.values_at(:text, :type, :canonical_name, :confidence)
        floor = config.entity_min_confidence
        return "Unknown entity type #{type.inspect}" unless config.entity_types.include?(type)
        return "Confidence #{confidence} below #{floor}" if confidence && confidence < floor

        names_problem(name, text)
      end

      # Describe what is wrong with a mention's canonical name or surface text
      #
      # @param name [String] the normalized canonical name
      # @param text [String] the normalized surface text
      # @return [String, nil] The first problem, or nil when both are usable names
      #
      def names_problem(name, text) = name_problem(name) || name_problem(text) || reference_problem(name, text)

      # Describe a mention that names nothing: its canonical name or its
      # surface text is a pronoun or a bare generic reference ("she", "the
      # company"). Stored, such a text would become an alias that almost any
      # query matches. Only extracted mentions are checked: an entity linked
      # by hand (HTM::EntityResolver) may have any name.
      #
      # @param names [Array<String>] the mention's normalized names
      # @return [String, nil] The problem, or nil when every one is a name
      #
      def reference_problem(*names)
        generic = names.find { HTM::EntityText.generic_reference?(it) }
        "Pronoun or generic reference #{generic.inspect} is not a name" if generic
      end

      # Describe what is wrong with an entity name
      #
      # @param name [String] a normalized name
      # @param max_length [Integer]
      # @return [String, nil] The problem, or nil when the name is usable
      #
      def name_problem(name, max_length: HTM.config.entity_max_name_length)
        return 'Empty entity name' if name.empty?

        length_problem(name, max_length:) || ('Entity name has no letter or digit' unless name.match?(/[\p{L}\p{N}]/))
      end

      # Describe a name or surface text too long to store
      #
      # @param name [String]
      # @param max_length [Integer]
      # @return [String, nil] The problem, or nil when it fits
      #
      def length_problem(name, max_length: HTM.config.entity_max_name_length)
        "Entity name longer than #{max_length} characters" if name.length > max_length
      end

      # Is this type one of the configured entity types?
      #
      # @param type [String, Symbol]
      # @return [Boolean]
      #
      def known_type?(type) = HTM.config.entity_types.include?(HTM::EntityText.normalize_type(type))
    end
  end
end
