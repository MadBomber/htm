# frozen_string_literal: true

require_relative 'errors'
require_relative 'tag_batch'

class HTM
  # Tag Service - Processes and validates hierarchical tags
  #
  # This service wraps the configured tag extractor and provides:
  # - Response parsing (string or array)
  # - Format validation (lowercase, alphanumeric, hyphens, colons)
  # - Depth validation (max 5 levels)
  # - Ontology consistency
  # - Circuit breaker protection for external LLM failures
  #
  # The actual LLM call is delegated to HTM.configuration.tag_extractor
  #
  class TagService
    TAG_FORMAT = /\A[a-z0-9-]+(:[a-z0-9-]+)*\z/  # Validation regex

    # What the prompt asks for when a text has no subject to tag
    NO_TAGS = /\A[`"']?none[`"']?\.?\z/i

    extend HTM::CircuitBreaker::Guarded

    class << self
      # Maximum tag hierarchy depth (configurable, default 4)
      #
      # @return [Integer] Max depth (3 colons max by default)
      #
      def max_depth
        HTM.configuration.max_tag_depth
      end
    end

    # Extract tags with validation and processing
    #
    # @param content [String] Text to analyze
    # @param existing_ontology [Array<String>] Sample of existing tags for context
    # @return [Array<String>] Validated tag names; with tag.mode controlled only
    #   vocabulary terms, and [] without a call when none is in sight
    # @raise [CircuitBreakerOpenError] If circuit breaker is open
    #
    def self.extract(content, existing_ontology: [])
      failing_as(HTM::TagError, "Tag extraction failed") do
        HTM::TagVocabulary.enabled? ? extract_terms(content, existing_ontology) : extract_free(content, existing_ontology)
      end
    end

    # Whether the configured extractor can tag several texts in one call: it
    # answers `batch` (texts and existing tags in, one tag list per text out).
    # The default extractor does; a lambda of your own does not. With a tag
    # vocabulary each text has candidates of its own, so none can.
    #
    # @return [Boolean]
    #
    def self.batches?
      !HTM::TagVocabulary.enabled? && HTM::Config::Validator.implements?(HTM.configuration.tag_extractor, :batch)
    end

    # Extract the tags of several texts, with one call when the extractor
    # can (see .batches?). The call is one call for the circuit breaker.
    #
    # @param texts [Array<String>] Texts to analyze
    # @param existing_ontology [Array<String>] Sample of existing tags for context
    # @return [Array<Array<String>>] one list of validated tags per text, in order
    # @raise [CircuitBreakerOpenError] If circuit breaker is open
    # @raise [HTM::TagError] If the call fails, or its reply does not answer
    #   for every text exactly once (see HTM::TagBatch)
    #
    def self.extract_batch(texts, existing_ontology: [])
      return texts.map { extract(it, existing_ontology:) } unless batches?

      failing_as(HTM::TagError, 'Batch tag extraction failed') do
        reply = circuit_breaker.call { HTM.configuration.tag_extractor.batch(texts, existing_ontology) }
        lists = HTM::TagBatch.lists(reply, texts.size)
        lists.map { validate_and_filter_tags(parse_tags(it)) }
      end
    end

    # The extractor's answers, checked by the block
    #
    # @param content [String]
    # @param names [Array<String>] existing tags, or the terms to choose from
    # @yieldparam answers [Array<String>]
    # @return [Object] the block's value
    #
    def self.ask(content, names)
      # Use circuit breaker to protect against cascading failures
      raw_tags = circuit_breaker.call { HTM.configuration.tag_extractor.call(content, names) }

      # The response may be a string or an array
      yield parse_tags(raw_tags)
    end

    # Tags the extractor made up, in the style of the existing ones
    #
    # @param content [String]
    # @param existing_ontology [Array<String>]
    # @return [Array<String>]
    #
    def self.extract_free(content, existing_ontology)
      ask(content, existing_ontology) { validate_and_filter_tags(it) }
    end

    # The vocabulary terms the extractor chose, and in mixed mode the tags it
    # made up as well
    #
    # @param content [String]
    # @param existing_ontology [Array<String>] used in mixed mode when no term is in sight
    # @return [Array<String>]
    #
    def self.extract_terms(content, existing_ontology)
      shortlist = HTM::TagVocabulary.candidates(content)
      mixed     = HTM.configuration.tag_mode == :mixed
      return mixed ? extract_free(content, existing_ontology) : [] if shortlist.empty?

      ask(content, shortlist.names) do |answers|
        terms = shortlist.accept(answers)
        terms.values.uniq | (mixed ? validate_and_filter_tags(answers - terms.keys) : [])
      end
    end

    # Parse tag response (handles string or array input)
    #
    # @param raw_tags [String, Array] Raw response from extractor
    # @return [Array<String>] Parsed tag strings; none for the answer NONE
    #
    def self.parse_tags(raw_tags)
      case raw_tags
      when Array
        tag_lines(raw_tags)
      when String
        tag_lines(raw_tags.split("\n"))
      else
        raise HTM::TagError, "Tag response must be Array or String, got #{raw_tags.class}"
      end
    end

    # @param lines [Array<#to_s>] a reply's lines
    # @return [Array<String>] the lines that are not blank and not NONE
    #
    def self.tag_lines(lines) = lines.map { it.to_s.strip }.reject { it.empty? || it.match?(NO_TAGS) }

    # Validate and filter tags
    #
    # @param tags [Array<String>] Parsed tags
    # @return [Array<String>] Valid tags only, none of them reserved (HTM::ReservedTags)
    #
    def self.validate_and_filter_tags(tags)
      valid   = tags.filter_map { accepted_tag(it) }.uniq
      allowed = HTM::ReservedTags.here.without(valid)
      (valid - allowed).each { HTM.logger.warn "TagService: Tag is reserved, skipping: #{it}" }
      allowed
    end

    # Return a tag if it is valid; otherwise log why and return nil
    #
    # @param tag [String] Normalized tag
    # @return [String, nil]
    #
    def self.accepted_tag(tag)
      problem = tag_problem(tag) or return tag

      HTM.logger.warn "TagService: #{problem}, skipping: #{tag}"
      nil
    end

    # Describe what is wrong with a tag
    #
    # @param tag [String] Tag to check
    # @return [String, nil] The problem, or nil when the tag is valid
    #
    def self.tag_problem(tag)
      return "Invalid tag format" unless tag.match?(TAG_FORMAT)

      depth = tag.count(':')
      max_tag_depth = max_depth
      return "Tag depth #{depth + 1} exceeds max #{max_tag_depth}" if depth >= max_tag_depth

      hierarchy_problem(tag.split(':'))
    end

    # Ontological validation of a tag's levels
    #
    # @param levels [Array<String>] The tag split on ':'
    # @return [String, nil] The problem, or nil when the hierarchy is sound
    #
    def self.hierarchy_problem(levels)
      count = levels.size
      # Self-containment: root == leaf creates a circular reference
      return "Self-containment detected (root == leaf)" if count > 1 && levels.first == levels.last
      # Duplicate segments indicate a circular/redundant hierarchy
      "Duplicate segment in hierarchy" if count != levels.uniq.size
    end

    # Validate single tag format
    #
    # @param tag [String] Tag to validate
    # @return [Boolean] True if valid
    #
    def self.valid_tag?(tag)
      tag.is_a?(String) && !tag.empty? && tag_problem(tag).nil?
    end

    # Parse hierarchical structure of a tag
    #
    # @param tag [String] Hierarchical tag (e.g., "ai:llm:embedding")
    # @return [Hash] Hierarchy structure
    #   {
    #     full: "ai:llm:embedding",
    #     root: "ai",
    #     parent: "ai:llm",
    #     levels: ["ai", "llm", "embedding"],
    #     depth: 3
    #   }
    #
    def self.parse_hierarchy(tag)
      levels = tag.split(':')
      depth = levels.size

      {
        full: tag,
        root: levels.first,
        parent: depth > 1 ? levels[0..-2].join(':') : nil,
        levels:,
        depth:
      }
    end
  end
end
