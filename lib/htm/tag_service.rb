# frozen_string_literal: true

require_relative 'errors'
require_relative 'tag_batch'
require 'active_support/core_ext/string/inflections'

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
        texts.zip(lists).map { |content, list| validate_and_filter_tags(parse_tags(list), content:) }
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
      ask(content, existing_ontology) { validate_and_filter_tags(it, content:) }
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
        terms.values.uniq | (mixed ? validate_and_filter_tags(answers - terms.keys, content:) : [])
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
    # @param content [String, nil] The text the tags came from; names it
    #   spells like AlchemyCMS stay plural (see proper_plurals)
    # @return [Array<String>] Valid tags only
    #
    def self.validate_and_filter_tags(tags, content: nil)
      keep = proper_plurals(content)
      tags.filter_map { accepted_tag(singularize_tag_levels(it, keep:)) }.uniq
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

    # Words that should NOT be singularized (proper nouns, technical terms, etc.)
    SINGULARIZE_SKIP_LIST = %w[
      rails kubernetes aws gcp azure s3 ios macos redis postgres
      postgresql mysql jenkins travis github gitlab mkdocs devops
      analytics statistics mathematics physics ethics dynamics
      graphics linguistics economics robotics
      pages windows
      dns gps sms aws https rss news rights
      ios ipados watchos tvos visionos chromeos webos
      mlops gitops finops secops devsecops llmops aiops
    ].freeze

    # Endings no English plural has, so a level ending in one is a name
    # (alchemycms, nextjs, saas), never a plural to trim
    NEVER_PLURAL_SUFFIXES = %w[cms js aas].freeze

    # Endings of words that are usually singular already:
    # -ics (analytics, robotics), -ss (class, access), -us (lupus, fetus,
    # precious), -is (arthritis, pelvis, diagnosis)
    SINGULAR_SUFFIXES = %w[ics ss us is].freeze

    # Plurals that end in -us or -is all the same. One that is missing here
    # stays plural, which does less harm than "arthriti" for arthritis.
    PLURALS_IN_US_OR_IS = %w[
      cpus emus gnus gpus gurus menus npus skus tpus
      alibis apis bikinis clis emojis guis kiwis kpis rabbis safaris skis taxis uis wikis
    ].freeze

    # Words in +content+ that end in "s" and are spelled as names:
    # an inner capital (AlchemyCMS, ActiveAgents, DNS) or an underscore
    # (active_jobs). Returned lowercased without "_" or "-", the way a tag
    # level is compared with them.
    #
    # @param content [String, nil]
    # @return [Array<String>]
    #
    def self.proper_plurals(content)
      return [] if content.nil? || content.empty?

      content.scan(/[A-Za-z][A-Za-z0-9_]*[sS]\b/)
             .select { |word| word[1..].match?(/[A-Z_]/) }
             .map { it.downcase.delete('_') }
             .uniq
    end

    # Normalize tag levels to singular form
    #
    # Converts plural levels to singular using ActiveSupport's singularize.
    # This ensures taxonomy consistency (e.g., "users" -> "user").
    #
    # Skips:
    # - Proper nouns and technical terms (Rails, MkDocs, etc.)
    # - Words ending in -ics (analytics, robotics, etc.)
    # - Words ending in -us or -is (lupus, arthritis, diagnosis, etc.), except
    #   plurals such as menus and apis
    # - Words that don't end in common plural patterns
    #
    # @param tag [String] Tag with potentially plural levels
    # @param keep [Array<String>] names to leave plural (see proper_plurals)
    # @return [String] Tag with all levels singularized
    #
    def self.singularize_tag_levels(tag, keep: [])
      levels = tag.split(':')
      singularized = levels.map do |level|
        singularize_level(level, keep: keep)
      end
      singularized.join(':')
    rescue NoMethodError
      # singularize not available (ActiveSupport not loaded)
      tag
    end

    # Singularize a single tag level with safety checks
    #
    # @param level [String] Single tag level
    # @param keep [Array<String>] names to leave plural (see proper_plurals)
    # @return [String] Singularized level or original if skipped
    #
    def self.singularize_level(level, keep: [])
      return level unless plural_candidate?(level, keep:)

      singular = level.singularize

      # Sanity check: if singularize made it weird, keep original
      # (e.g., "pages" -> "page" is fine, but "bus" -> "bu" is not)
      return level if singular.length < level.length - 2

      HTM.logger.debug "TagService: Normalized '#{level}' to '#{singular}'" if singular != level
      singular
    end

    # Does a tag level look like a regular plural worth singularizing?
    #
    # @param level [String] Single tag level
    # @param keep [Array<String>] names to leave plural (see proper_plurals)
    # @return [Boolean]
    #
    def self.plural_candidate?(level, keep: [])
      lowered = level.downcase
      # Names the source text spells as names (AlchemyCMS, active_jobs)
      return false if keep.include?(lowered.delete('-_'))
      # The level, or the last word of a hyphenated level, decides
      word = lowered.split('-').last
      return false if SINGULARIZE_SKIP_LIST.include?(word)
      return true if PLURALS_IN_US_OR_IS.include?(word)
      # Endings no plural has, or that are usually singular
      return false if lowered.end_with?(*NEVER_PLURAL_SUFFIXES, *SINGULAR_SUFFIXES)

      # Very short words are never singularized
      level.length > 2 && level.end_with?('s')
    end
  end
end
