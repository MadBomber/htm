# frozen_string_literal: true

require 'chronic'
require 'date'
require 'time'

class HTM
  # Event time: when a memory happened, as opposed to when HTM stored it.
  #
  # Turns caller input (Time, Date, ISO8601 or natural language) into a Time,
  # checks time axes, and infers the event time a piece of text states
  # relative to when it was written ("yesterday", "3 days ago",
  # "last Tuesday", "March 3, 2025", "in 1969").
  #
  # Inference is deterministic (Chronic), never calls an LLM, and only
  # accepts times at or before the moment the text was written.
  module EventTime
    # Time axes a timeframe can read: when it happened, or when it was stored
    AXES = %i[event recorded].freeze

    # Where a node's occurred_at came from
    SOURCES = %w[recorded stated inferred derived frontmatter file].freeze

    COUNT = '(?:\d+|one|two|three|four|five|six|seven|eight|nine|ten|a\s+few|few|several|a\s+couple\s+of)'

    # Written counts as numbers, for "two weeks ago"
    WORD_COUNTS = {
      'one' => 1, 'two' => 2, 'three' => 3, 'four' => 4, 'five' => 5, 'six' => 6, 'seven' => 7,
      'eight' => 8, 'nine' => 9, 'ten' => 10, 'few' => 3, 'a few' => 3, 'several' => 3, 'a couple of' => 2
    }.freeze

    # Time expressions a statement can carry, most specific first
    PATTERNS = begin
      month = '(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|' \
              'sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)'
      weekday = '(?:monday|tuesday|wednesday|thursday|friday|saturday|sunday)'
      unit = '(?:minutes?|hours?|days?|weeks?|months?|years?)'
      [
        /\b\d{4}-\d{2}-\d{2}(?:[T ]\d{2}:\d{2}(?::\d{2})?(?:Z|[+-]\d{2}:?\d{2})?)?\b/,
        /\b#{month}\.?\s+\d{1,2}(?:st|nd|rd|th)?,?\s+\d{4}\b/i,
        /\b#{month}\s+\d{4}\b/i,
        /\b(?:in|during|since)\s+(?:1[5-9]|20)\d{2}\b/i,
        /\b#{COUNT}\s+#{unit}\s+ago\b/i,
        /\b(?:yesterday|last\s+night)\b/i,
        /\blast\s+(?:week|month|year|#{weekday})\b/i,
        /\bon\s+#{weekday}\b/i
      ].freeze
    end

    module_function

    # The event-time columns for a new node
    #
    # A stated occurred_at wins ('stated'); otherwise, with event_time.infer
    # on, a time the content states ('inferred'); otherwise none, and the
    # database sets occurred_at to created_at ('recorded').
    #
    # @param content [String] the memory text
    # @param occurred_at [Time, nil] when it happened, as the caller stated
    # @param occurred_until [Time, nil] end of the event span
    # @param valid_from [Time, nil] when the stated state became true
    # @param valid_until [Time, nil] when it stopped being true
    # @param now [Time] when the content is being recorded
    # @return [Hash] node columns: time_source:, plus the given times and
    #   any inferred occurred_at
    def for_content(content, now: Time.now, **times)
      occurred_at, occurred_until = times.values_at(:occurred_at, :occurred_until)
      stated = times.slice(:occurred_until, :valid_from, :valid_until).compact
      return stated.merge(occurred_at:, time_source: 'stated') if occurred_at

      inferred = infer(content, reference: now) if HTM.config.infer_event_time
      return stated.merge(time_source: 'recorded') unless inferred && (occurred_until.nil? || inferred <= occurred_until)

      stated.merge(occurred_at: inferred, time_source: 'inferred')
    end

    # The event-time columns a derived node (proposition, digest, merge)
    # takes from the node(s) it comes from
    #
    # @param sources [Array<#occurred_at>] nodes or rows with occurred_at,
    #   occurred_until, valid_from, valid_until
    # @return [Hash] occurred_at: (earliest), occurred_until: (latest end,
    #   when the span is longer than an instant), valid_from:, valid_until:
    #   (from a single source only), time_source: 'derived'
    def derived_from(*sources)
      sources = sources.flatten.compact
      spans = sources.map { span_of(it) }
      start = spans.filter_map(&:first).min
      return {} unless start

      stop = spans.filter_map(&:last).max
      validity = sources.one? ? validity_of(sources.first) : {}
      { occurred_at: start, occurred_until: (stop if stop > start), time_source: 'derived', **validity }
    end

    # @return [Array(Time, Time)] when +source+ started and ended (its start when it has no end)
    def span_of(source)
      start = value(source, :occurred_at)
      [start, value(source, :occurred_until) || start]
    end

    # @return [Hash] +source+'s valid_from: and valid_until:
    def validity_of(source) = { valid_from: value(source, :valid_from), valid_until: value(source, :valid_until) }

    # Event-time columns for text derived from +source+ (a proposition): a
    # time the text states, read relative to when the source was recorded,
    # else the source's own event time
    #
    # @param text [String] the derived text
    # @param source [HTM::Models::Node] the node it was derived from
    # @return [Hash] node columns
    def for_derived_text(text, source)
      stated = infer(text, reference: value(source, :created_at) || Time.now) if HTM.config.infer_event_time
      return { occurred_at: stated, time_source: 'inferred' } if stated

      derived_from(source)
    end

    # @return [Object, nil] the field of a model or a row Hash
    def value(source, field)
      source.is_a?(Hash) ? source[field] || source[field.to_s] : source.public_send(field)
    end

    # @param axis [Symbol, String, nil] :event (default when nil) or :recorded
    # @return [Symbol]
    # @raise [ArgumentError] for any other axis
    def axis!(axis)
      name  = axis.to_s
      value = name.empty? ? :event : name.to_sym
      raise ArgumentError, "time_axis must be one of: #{AXES.join(', ')}" unless AXES.include?(value)

      value
    end

    # A caller's time argument as a Time
    #
    # @param value [nil, Time, Date, DateTime, String] ISO8601 or natural
    #   language ("yesterday", "last Tuesday", "March 3, 2025")
    # @param name [String] argument name for the error message
    # @param now [Time] what relative expressions are relative to
    # @return [Time, nil]
    # @raise [ArgumentError] for an unparseable value
    def coerce(value, name = 'time', now: Time.now)
      case value
      when nil then nil
      when Time then value
      when DateTime, Date then value.to_time
      when String then parse(value, name, now:)
      else raise ArgumentError, "#{name} must be a Time, Date or String, got #{value.class}"
      end
    end

    # @return [Time, nil] nil for blank text
    # @raise [ArgumentError] when the text is not a time
    def parse(text, name, now:)
      text = text.strip
      return if text.empty?
      return Time.parse(text) if text.match?(/\A\d{4}-\d{2}-\d{2}/)

      phrase = TimeframeExtractor::PeriodPhrase.find(text)
      start  = phrase ? part_start(phrase, now) : chronic(text, now:)&.begin
      start or raise ArgumentError, "#{name}: cannot read #{text.inspect} as a time"
    end

    # The event time +content+ states, read relative to +reference+ (when the
    # text was written). The first expression found wins.
    #
    # @param content [String]
    # @param reference [Time] when the text was written
    # @return [Time, nil] nil when the text states no past time
    def infer(content, reference: Time.now)
      text = content.to_s
      phrase = TimeframeExtractor::PeriodPhrase.find(text)
      start  = part_start(phrase, reference) if phrase
      expression = [*expressions(text, phrase), *(phrase if start)].min_by { it.begin(0) }
      return unless expression

      time = expression.equal?(phrase) ? start : expression_time(expression[0], reference)
      time if time && time <= reference
    end

    # The time expressions in +text+, without the words of a part of a period
    # ("last week" in "the last week of August 2023"), which are not one alone
    #
    # @param text [String]
    # @param phrase [TimeframeExtractor::PeriodPhrase, nil] the part of a period it names
    # @return [Array<MatchData>] the first match of each pattern
    def expressions(text, phrase)
      found = PATTERNS.filter_map { |pattern| text.match(pattern) }
      phrase ? found.reject { phrase.part_words?(it.begin(0)) } : found
    end

    # @param phrase [TimeframeExtractor::PeriodPhrase]
    # @param now [Time] what a period without a year is relative to
    # @return [Time, nil] when that part began; nil when its dates are not clear
    def part_start(phrase, now) = phrase.range(now:, week_start: HTM.config.week_start.to_sym)&.begin

    # @return [Time, nil] start of the period +expression+ names
    def expression_time(expression, reference)
      if (year = expression[/\A(?:in|during|since)\s+(\d{4})\z/i, 1])
        return Time.new(year.to_i, 1, 1)
      end
      return Time.parse(expression) if expression.match?(/\A\d{4}-\d{2}-\d{2}/)

      chronic(normalize_count(expression), now: reference)&.begin
    end

    # "a few days ago" => "3 days ago" (Chronic reads digits only)
    def normalize_count(expression)
      expression.sub(/\A#{COUNT}/i) { |count| WORD_COUNTS.fetch(count.downcase.gsub(/\s+/, ' '), count).to_s }
    end

    # @return [Range<Time>, nil] Chronic's span for +text+, read as the past
    def chronic(text, now:)
      Chronic.parse(text, now:, context: :past, guess: false, week_start: HTM.config.week_start.to_sym)
    rescue StandardError
      nil
    end
  end
end
