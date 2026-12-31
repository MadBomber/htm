# frozen_string_literal: true

require 'chronic'

class HTM
  # Timeframe Extractor - Extracts temporal expressions from queries
  #
  # This service parses natural language time expressions from recall queries
  # and returns both the timeframe and the cleaned query text.
  #
  # Supports:
  # - Standard time expressions via Chronic gem ("yesterday", "last week", etc.)
  # - "few" keyword mapped to FEW constant (e.g., "few days ago" → "3 days ago")
  # - "recent/recently" without units defaults to FEW days
  # - Parts of a named period ("the last week of August 2023"); see PeriodPhrase
  #
  # @example Basic usage
  #   result = TimeframeExtractor.extract("what did we discuss last week about PostgreSQL")
  #   result[:query]     # => "what did we discuss about PostgreSQL"
  #   result[:timeframe] # => #<Range: 2025-11-21..2025-11-28>
  #
  # @example With "few" keyword
  #   result = TimeframeExtractor.extract("show me notes from a few days ago")
  #   result[:timeframe] # => Time object for 3 days ago
  #
  # @example With "recently"
  #   result = TimeframeExtractor.extract("what did we recently discuss")
  #   result[:timeframe] # => Range from 3 days ago to now
  #
  # @example As if asked at another moment
  #   TimeframeExtractor.extract("what changed yesterday", now: Time.utc(2026, 2, 14))
  #   # timeframe: 2026-02-13 00:00:00 UTC..2026-02-13 23:59:59 UTC
  #
  class TimeframeExtractor
    # The numeric value for "few" and "recently" without units
    FEW = 3

    # Word-to-number mapping for written numbers
    WORD_NUMBERS = {
      'a' => 1, 'an' => 1, 'one' => 1, 'two' => 2, 'three' => 3, 'four' => 4, 'five' => 5,
      'six' => 6, 'seven' => 7, 'eight' => 8, 'nine' => 9, 'ten' => 10
    }.freeze

    # A written count ("a", "an", "one".."ten") directly before a time unit
    WRITTEN_COUNT = /
      \b(?:an?|one|two|three|four|five|six|seven|eight|nine|ten)
      (?=\s+(?:seconds?|minutes?|hours?|days?|weeks?|months?|years?)\b)
    /ix

    # Seconds per singular time unit (used by parse_last_x and parse_recent)
    UNIT_SECONDS = {
      'second' => 1,
      'minute' => 60,
      'hour'   => 3_600,
      'day'    => 86_400,
      'week'   => 604_800,
      'month'  => 2_592_000,
      'year'   => 31_536_000
    }.freeze

    # Regular expressions that find temporal expressions in a query
    module Patterns
      # Time unit patterns for matching
      TIME_UNITS = %w[
        seconds? minutes? hours? days? weeks? months? years?
      ].join('|').freeze

      # A count of units: digits, a written number, "a"/"an", "few" or "several"
      COUNT = '(?:\d+|an?|one|two|three|four|five|six|seven|eight|nine|ten|few|a\s+few|several)'

      # Patterns for temporal expressions (order matters - more specific first)
      # Each pattern should match ORIGINAL text (including "few", "a few")
      TEMPORAL = [
        # "between X and Y" - date ranges
        /\bbetween\s+(.+?)\s+and\s+(.+?)(?=\s+(?:about|regarding|for|on|with)|$)/i,

        # "from X to Y" - date ranges
        /\bfrom\s+(.+?)\s+to\s+(.+?)(?=\s+(?:about|regarding|for|on|with)|$)/i,

        # "since X" - from date to now
        /\bsince\s+(.+?)(?=\s+(?:about|regarding|for|on|with)|$)/i,

        # "before/after X"
        /\b(before|after)\s+(.+?)(?=\s+(?:about|regarding|for|on|with)|$)/i,

        # "(in the) last/past X units" (including "few", "a few", "several")
        /\b(?:in\s+the\s+)?(?:last|past)\s+#{COUNT}\s+(?:#{TIME_UNITS})\b/i,

        # "(in the) past week/month/year" and "(in the) last/past hour/minute/second/day":
        # rolling windows ("last week/month/year" stay calendar periods)
        /\b(?:in\s+the\s+)?(?:(?:last|past)\s+(?:an?\s+)?(?:hour|minute|second|day)|past\s+(?:week|month|year))\b/i,

        # "weekend before last" / "the weekend before last"
        /\b(?:the\s+)?weekend\s+before\s+last\b/i,

        # "N weekends ago" (numeric or written)
        /\b(?:\d+|one|two|three|four|five|six|seven|eight|nine|ten|few|a\s+few|several)\s+weekends?\s+ago\b/i,

        # "a few X ago" or "few X ago"
        /\b(?:a\s+)?few\s+(?:#{TIME_UNITS})\s+ago\b/i,

        # "X units ago" ("3 days ago", "an hour ago", "two weeks ago")
        /\b#{COUNT}\s+(?:#{TIME_UNITS})\s+ago\b/i,

        # "last/this/next weekend"
        /\b(?:last|this|next)\s+weekend\b/i,

        # "last/this/next X" (week, month, year, monday, etc.)
        /\b(?:last|this|next)\s+(?:week|month|year|monday|tuesday|wednesday|thursday|friday|saturday|sunday)\b/i,

        # "recently" or "recent" as standalone or with context
        /\b(?:recently|recent)\b/i,

        # Standard time words
        /\b(?:yesterday|today|tonight|this\s+morning|this\s+afternoon|this\s+evening|last\s+night)\b/i
      ].freeze

      # Expressions whose timeframe extends from the start of the period to now
      THROUGH_NOW = /\A(?:since\s+.+|today|this\s+(?:week|month|year))\z/i
    end

    # Result structure for extracted timeframe
    Result = Struct.new(:query, :timeframe, :original_expression, keyword_init: true)

    class << self
      # Extract timeframe from a query string
      #
      # @param query [String] The query to parse
      # @param now [Time] the moment relative expressions are measured from;
      #   the timeframe is in its zone
      # @return [Result] Struct with :query (cleaned), :timeframe, :original_expression
      #
      def extract(query, now: Time.now)
        return Result.new(query: query, timeframe: nil, original_expression: nil) if query.nil? || query.strip.empty?

        # "the last week of August 2023" is not last week: whether or not its
        # dates are clear, the patterns below would misread it
        phrase = PeriodPhrase.find(query)
        phrase ? extract_period_part(phrase, now) : extract_pattern(query, now)
      end

      # Check if query contains a temporal expression
      #
      # @param query [String] The query to check
      # @return [Boolean]
      #
      def temporal?(query)
        return false if query.nil? || query.strip.empty?

        !PeriodPhrase.find(query).nil? || Patterns::TEMPORAL.any? { |pattern| query.match?(pattern) }
      end

      # Parse a whole string as one temporal expression ("last 30 days",
      # "3 days ago", "March 3, 2025"), without looking for it inside a query
      #
      # @param expression [String]
      # @param now [Time] the moment it is measured from
      # @return [Range, Time, nil] nil when the string is not a time expression
      def parse(expression, now: Time.now)
        text = expression.strip
        phrase = PeriodPhrase.find(text)
        phrase ? extract_period_part(phrase, now).timeframe : parse_expression(text, now)
      end

      private

      # Try each pattern, in order, against the ORIGINAL query
      #
      # @param query [String]
      # @param now [Time]
      # @return [Result] without a timeframe when no pattern finds one
      def extract_pattern(query, now)
        Patterns::TEMPORAL.each do |pattern|
          match = query.match(pattern)
          next unless match

          original_expression = match[0].strip
          timeframe = parse_expression(original_expression, now)
          next unless timeframe

          # Remove the matched expression from query
          cleaned_query = clean_query(query, original_expression)

          return Result.new(
            query: cleaned_query,
            timeframe: timeframe,
            original_expression: original_expression
          )
        end

        # No temporal expression found
        Result.new(query: query, timeframe: nil, original_expression: nil)
      end

      # Extract a part of a named period ("the last week of August 2023",
      # "since the first Monday of May")
      #
      # @param phrase [PeriodPhrase] found in the query
      # @param now [Time]
      # @return [Result] without a timeframe when the dates are not clear
      def extract_period_part(phrase, now)
        query = phrase.text
        range = phrase.range(now:, week_start: fetch_week_start) if phrase.alone?
        since = phrase.pre_match[/\bsince\s+\z/i]
        range = through(range.begin, now) if range && since
        return Result.new(query:, timeframe: nil, original_expression: nil) unless range

        expression = "#{since}#{phrase}"
        Result.new(query: clean_query(query, expression), timeframe: range, original_expression: expression)
      end

      # @return [Range<Time>, nil] from +start+ to +now+; nil when it is still to come
      def through(start, now) = (start..now if start <= now)

      # Normalize "few" and "a few" to the FEW constant value
      #
      # @param text [String] Text to normalize
      # @return [String] Normalized text
      #
      def normalize_few_keywords(text)
        few = FEW.to_s
        text
          .gsub(/\ba\s+few\b/i, few)
          .gsub(/\bfew\b/i, few)
          .gsub(/\bseveral\b/i, few)
          .gsub(WRITTEN_COUNT) { |word| parse_number(word).to_s }
      end

      # Parse a temporal expression into a timeframe
      #
      # @param expression [String] The temporal expression
      # @param now [Time] the moment it is measured from
      # @return [Time, Range, nil] Parsed timeframe
      #
      def parse_expression(expression, now)
        return parse_recent(now) if expression.match?(/\b(?:recently|recent)\b/i)
        return Weekend.ago(2, now) if expression.match?(/\bweekend\s+before\s+last\b/i)
        return Weekend.ago(1, now) if expression.match?(/\blast\s+weekend\b/i)
        return Weekend.this(now) if expression.match?(/\bthis\s+weekend\b/i)

        if (match = expression.match(/\b(\d+|one|two|three|four|five|six|seven|eight|nine|ten|few|a\s+few|several)\s+weekends?\s+ago\b/i))
          return Weekend.ago(parse_number(match[1]), now)
        end

        return parse_this_week(now) if expression.match?(/\Athis\s+week\z/i)

        normalized = normalize_few_keywords(expression)
        UnitSpan.parse(normalized, week_start: fetch_week_start, now:) ||
          chronic_parse_expression(normalized.gsub(/\bin\s+the\s+/i, ''), now)
      end

      # Parse a number from string (numeric or written word)
      #
      # @param str [String] Number as digit or word
      # @return [Integer] Parsed number
      #
      def parse_number(str)
        normalized = str.downcase.strip
        return FEW if ['few', 'a few', 'several'].include?(normalized)
        return WORD_NUMBERS[normalized] if WORD_NUMBERS.key?(normalized)
        normalized.to_i
      end

      # Recall looks backwards, so Chronic is parsed in past context.
      # Periods that are still in progress ("today", "this month",
      # "since monday") run from their start through now. Chronic's span
      # ends where the next period begins and searches include a range's
      # end, so the range stops a second earlier ("yesterday" ends 23:59:59).
      def chronic_parse_expression(expr, now)
        options = { week_start: fetch_week_start, context: :past, now: Zone.wall_clock(now) }
        result  = Chronic.parse(expr, guess: false, **options)

        if result.is_a?(Range)
          range_end = expr.match?(Patterns::THROUGH_NOW) ? now : Zone.restore(now, result.end) - 1
          return Zone.restore(now, result.begin)..range_end
        end

        moment = Chronic.parse(expr, **options)
        Zone.restore(now, moment) if moment
      end

      # Chronic ignores week_start for "this week" in past context and, on the
      # first day of the week, returns the week that just ended.
      def parse_this_week(now)
        start_wday = fetch_week_start == :monday ? 1 : 0
        start_date = Date.new(now.year, now.month, now.day) - ((now.wday - start_wday) % 7)
        Zone.midnight(now, start_date)..now
      end

      def fetch_week_start = HTM.configuration.week_start

      # Parse "recently" to a range from FEW days ago to now
      #
      # @param now [Time]
      # @return [Range] Time range
      #
      def parse_recent(now)
        seconds = FEW * UNIT_SECONDS['day']
        (now - seconds)..now
      end

      # Clean the query by removing the temporal expression
      #
      # @param query [String] Original query
      # @param expression [String] Expression to remove
      # @return [String] Cleaned query
      #
      def clean_query(query, expression)
        # Escape special regex characters in the expression
        escaped = Regexp.escape(expression)

        query
          .sub(/#{escaped}/i, '')      # Remove the expression
          .gsub(/\s{2,}/, ' ')          # Collapse multiple spaces
          .gsub(/\s+([,.])/,  '\1')     # Fix space before punctuation
          .strip
      end
    end
  end
end

require_relative 'timeframe_extractor/zone'
require_relative 'timeframe_extractor/unit_span'
require_relative 'timeframe_extractor/weekend'
require_relative 'timeframe_extractor/period_phrase'
