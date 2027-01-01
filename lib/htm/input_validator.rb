# frozen_string_literal: true

class HTM
  # Validates arguments to HTM's public API. Every check raises
  # HTM::ValidationError with a message naming the offending argument.
  module InputValidator
    # Hierarchical tag format: lowercase alphanumeric/hyphen segments joined by colons
    TAG_FORMAT = /\A[a-z0-9-]+(:[a-z0-9-]+)*\z/

    # Validates content passed to HTM#remember and returns it stripped
    #
    # @param content [Object] Raw content
    # @return [String] Stripped content
    # @raise [ValidationError] if content is nil, blank or too large
    #
    def self.remember_content!(content)
      raise ValidationError, "Content cannot be nil" if content.nil?

      text = content.to_s.strip
      raise ValidationError, "Content cannot be empty" if text.empty?
      raise ValidationError, "Content exceeds maximum size (#{MAX_VALUE_LENGTH} bytes)" if text.bytesize > MAX_VALUE_LENGTH

      text
    end

    # @param tags [Array<String>] Manual tags passed to HTM#remember
    # @raise [ValidationError] if tags is not an Array or holds a malformed tag
    def self.tags!(tags)
      array!(tags, "tags")
      tags.each { tag!(it) }
    end

    # @param tag [Object] A single manual tag
    # @raise [ValidationError] unless tag is a String in {TAG_FORMAT}
    def self.tag!(tag)
      return if tag.is_a?(String) && tag.match?(TAG_FORMAT)

      raise ValidationError, "Invalid tag format: #{tag.inspect}. " \
                             "Tags must be lowercase alphanumeric with hyphens, separated by colons."
    end

    # @param array [Object] Value that must be an Array
    # @param name [String] Argument name for the error message
    # @param max_size [Integer] Largest allowed size
    # @raise [ValidationError] if array is not an Array or is too large
    def self.array!(array, name, max_size: MAX_ARRAY_SIZE)
      raise ValidationError, "#{name} must be an Array" unless array.is_a?(Array)
      raise ValidationError, "#{name} too large (max #{max_size} items)" if array.size > max_size
    end

    # @param strategy [Object] Search strategy passed to HTM#recall
    # @raise [ValidationError] unless strategy is one of {HTM::VALID_RECALL_STRATEGIES}
    def self.recall_strategy!(strategy)
      raise ValidationError, "Strategy must be a Symbol" unless strategy.is_a?(Symbol)
      return if VALID_RECALL_STRATEGIES.include?(strategy)

      raise ValidationError, "Invalid strategy: #{strategy}. Must be one of #{VALID_RECALL_STRATEGIES.join(', ')}"
    end

    # @param timeframe [Object] Timeframe passed to HTM#recall
    # @raise [ValidationError] unless HTM::Timeframe accepts it
    def self.timeframe!(timeframe)
      return if HTM::Timeframe.valid?(timeframe)

      raise ValidationError, "Invalid timeframe type: #{timeframe.class}. " \
                             "Expected nil, Range, Array<Range>, Date, DateTime, Time, String, or :auto"
    end

    # @param axis [Object] :event, :recorded (or their String forms), or nil
    # @return [Symbol] the axis
    # @raise [ValidationError] for any other axis
    def self.time_axis!(axis)
      HTM::EventTime.axis!(axis)
    rescue ArgumentError, NoMethodError
      raise ValidationError, "time_axis must be one of: #{HTM::EventTime::AXES.join(', ')}"
    end

    # @param value [nil, Time, Date, DateTime, String] a moment; Strings may
    #   be ISO8601 or natural language ("yesterday", "March 3, 2025")
    # @param name [String] argument name for the error message
    # @return [Time, nil]
    # @raise [ValidationError] when the value is not a time
    def self.time!(value, name)
      HTM::EventTime.coerce(value, name)
    rescue ArgumentError => e
      raise ValidationError, e.message
    end

    # The event-time arguments of HTM#remember, as Times
    #
    # @param times [Hash] occurred_at:, occurred_until:, valid_from:, valid_until:
    # @return [Hash] the same keys with Time (or nil) values
    # @raise [ValidationError] for a value that is not a time, or a span that ends before it starts
    def self.event_times!(**times)
      times = times.to_h { |name, value| [name, time!(value, name.to_s)] }
      span!(times, :occurred_at, :occurred_until)
      span!(times, :valid_from, :valid_until)
      times
    end

    # @raise [ValidationError] when times[stop] is before times[start]
    def self.span!(times, start, stop)
      first, last = times.values_at(start, stop)
      return unless first && last && last < first

      raise ValidationError, "#{stop} must not be before #{start}"
    end

    # @param value [Object] Value that must be true or false
    # @param name [String] Argument name for the error message
    # @return [Boolean] the value
    # @raise [ValidationError] unless value is true or false
    def self.boolean!(value, name)
      raise ValidationError, "#{name} must be true or false" unless [true, false].include?(value)

      value
    end

    # @param value [Object] Value that must be a positive Integer
    # @param name [String] Argument name for the error message
    # @raise [ValidationError] unless value is a positive Integer
    def self.positive_integer!(value, name)
      raise ValidationError, "#{name} must be a positive Integer" unless value.is_a?(Integer) && value.positive?
    end

    # @param value [nil, Integer, String, Array] node id(s), such as those HTM#remember(supersedes:) retires
    # @param name [String] the argument, for the error message
    # @param max_size [Integer] most ids there may be
    # @return [Array<Integer>] the ids, de-duplicated
    # @raise [ValidationError] unless every id is a positive integer
    def self.node_ids!(value, name, max_size: MAX_ARRAY_SIZE)
      ids = Array(value).map { it.is_a?(String) && it.strip.match?(/\A\d+\z/) ? it.to_i : it }
      array!(ids, name, max_size:)
      ids.each { positive_integer!(it, name) }
      ids.uniq
    end

    # @param ids [Array<Integer>] node ids
    # @param scope [Sequel::Dataset] the nodes they must be among
    # @param message [String] error message, followed by the missing ids
    # @return [Array<Integer>] the ids
    # @raise [ValidationError] when any id has no node in +scope+
    def self.known_nodes!(ids, scope, message)
      missing = scope.missing_ids(ids)
      return ids if missing.empty?

      raise ValidationError, "#{message} #{missing.join(', ')}"
    end

    # @param value [nil, String, Symbol] kind of change: removed, restored or changed
    # @return [String, nil]
    # @raise [ValidationError] for anything else
    def self.transition!(value)
      transition = value.to_s.strip.downcase
      return nil if transition.empty?
      return transition if HTM::TRANSITIONS.include?(transition)

      raise ValidationError, "transition must be one of: #{HTM::TRANSITIONS.join(', ')}"
    end

    # @param value [Object] a session id
    # @return [String, nil] it as a String; nil for nil
    # @raise [ValidationError] if it is blank or longer than {MAX_KEY_LENGTH}
    def self.session!(value)
      return if value.nil?

      text = value.to_s.strip
      return text if text.length.between?(1, MAX_KEY_LENGTH)

      raise ValidationError, "session must have 1 to #{MAX_KEY_LENGTH} characters (got #{value.inspect[0, 60]})"
    end

    # @param value [Object] session id(s) a recall is limited to
    # @return [String, Array<String>, nil]
    # @raise [ValidationError] for a blank session or an empty list
    def self.sessions!(value)
      return session!(value) unless value.is_a?(Array)
      raise ValidationError, "session needs at least one session" if value.empty?

      value.map { session!(it) or raise ValidationError, "session cannot be nil" }.uniq
    end

    # Most node ids a search can be limited to: a hybrid one takes about two seconds with as many
    MAX_CHOSEN_NODES = 1_000_000

    # @param value [Object] node id(s) a search is limited to
    # @return [Array<Integer>, nil] them, each once; empty for an empty list, which no node matches; nil for nil
    # @raise [ValidationError] unless every id is a positive integer, and for more than MAX_CHOSEN_NODES
    def self.chosen_nodes!(value) = value.nil? ? nil : node_ids!(value, 'node_ids', max_size: MAX_CHOSEN_NODES)

    # Most results a recall skips: more than a memory holds, and what PostgreSQL can count
    MAX_OFFSET = 1_000_000_000

    # @param value [Object] results to skip
    # @return [Integer]
    # @raise [ValidationError] unless it is an Integer from 0 to MAX_OFFSET
    def self.offset!(value)
      return value if value.is_a?(Integer) && value.between?(0, MAX_OFFSET)

      raise ValidationError, "offset must be an Integer from 0 to #{MAX_OFFSET} (got #{value.inspect})"
    end

    # @param sources [Object] the searches a hybrid recall fuses
    # @return [Array<Symbol>] them, each once
    # @raise [ValidationError] for an empty list or an unknown search
    def self.search_sources!(sources)
      known = HTM::LongTermMemory::HybridSearch::RrfSql::SOURCES.keys
      names = Array(sources).map { it.to_s.to_sym }.uniq
      return names if names.any? && (names - known).empty?

      raise ValidationError, "sources must be one or more of: #{known.join(', ')} (got #{sources.inspect})"
    end

    # @param key [Object] the metadata key whose values a search counts and lists once each
    # @return [String, nil] it as a String; nil for nil
    # @raise [ValidationError] unless it is a String or Symbol that is not blank
    def self.distinct!(key)
      return if key.nil?

      name = key.to_s
      return name if (key.is_a?(String) || key.is_a?(Symbol)) && !name.strip.empty?

      raise ValidationError, "distinct must name a metadata key (got #{key.inspect})"
    end

    # @param service [Object, nil] what embeds a query in place of HTM
    # @return [Object, nil] it
    # @raise [ValidationError] unless it can embed a query
    def self.embedding_service!(service)
      return service if service.nil? || %i[embed_query embed].any? { HTM::Config::Validator.implements?(service, it) }

      raise ValidationError, "embedding_service must respond to embed_query or embed (got #{service.class})"
    end

    # @param metadata [Object] metadata values a search is limited to
    # @raise [ValidationError] as metadata! does, and for a key with an empty Array: no value would do
    def self.metadata_filter!(metadata)
      metadata!(metadata)
      metadata.each do |key, value|
        raise ValidationError, "metadata #{key} needs at least one value" if value == []

        Array(value).grep(HTM::MetadataMatch) { metadata_match!(key, it.wanted) }
      end
    end

    # @param key [String, Symbol] the metadata key it is a value of
    # @param wanted [Object] what a HTM::MetadataMatch asks
    # @raise [ValidationError] if it asks nothing, or something a metadata filter cannot
    def self.metadata_match!(key, wanted)
      metadata_filter!(wanted)
      raise ValidationError, "the MetadataMatch of metadata #{key} needs at least one key" if wanted.empty?
    end

    # @param metadata [Object] Metadata that must be a Hash with String or Symbol keys
    # @raise [ValidationError] if metadata is not a Hash or has another key type
    def self.metadata!(metadata)
      raise ValidationError, "Metadata must be a Hash" unless metadata.is_a?(Hash)
      return if metadata.each_key.all? { it.is_a?(String) || it.is_a?(Symbol) }

      raise ValidationError, "Metadata keys must be strings or symbols"
    end
  end
end
