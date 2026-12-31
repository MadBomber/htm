# frozen_string_literal: true

require 'date'
require_relative 'zone'
require_relative 'period_part'

class HTM
  class TimeframeExtractor
    # The words that name a period: "August 2023", "Q3", "last year"
    module PeriodPatterns
      MONTH = '(?:jan(?:uary)?|feb(?:ruary)?|mar(?:ch)?|apr(?:il)?|may|june?|july?|aug(?:ust)?|' \
              'sep(?:t(?:ember)?)?|oct(?:ober)?|nov(?:ember)?|dec(?:ember)?)'

      # A date with a day, or an ISO8601 month
      DATE = /(?:\d{4}-\d{2}|\d{1,2}(?:st|nd|rd|th)?\s+(?:of\s+)?#{MONTH}\b|#{MONTH}\.?\s+\d)/i

      # Any period a part can be taken of
      PERIOD = begin
        year = '(?:1[89]|20)\d{2}'
        dated = /(?:,?\s+(?:of\s+)?(?:(?<year>#{year})|(?<year_offset>last|this|next)\s+year)\b)?/i
        month = /(?<month>#{MONTH})\b\.?(?!\s+\d{1,2}(?:st|nd|rd|th)?\b)/i
        # "last quarter" is the fourth only with a year; alone it is relative
        fourth = /last(?=\s+quarter,?\s+(?:of\s+)?(?:#{year}|(?:last|this|next)\s+year)\b)/i
        quarter = /(?:q(?<quarter>[1-4])|(?:the\s+)?(?<quarter>first|second|third|fourth|#{fourth})\s+quarter)\b/i
        relative = /(?<offset>last|this|next)\s+(?<unit>week|month|quarter|year)\b(?!-\w)/i
        /(?:(?:#{month}|#{quarter})#{dated}|(?<alone>#{year})\b(?!-\d)|#{relative})/i
      end

      # Periods with no dates of their own: "the month", "late August"
      VAGUE = /the\s+(?:last\s+)?(?:week|month|quarter|year)(?![-\w])|(?:early|mid|late)[-\s]+#{MONTH}\b/i
    end

    # A phrase in a text that takes a part of a named period: "the last week
    # of August 2023", "the first Monday of May", "the second half of last year".
    #
    # Such a phrase holds words that mean something else alone ("last week"),
    # so it is looked for first. One whose dates are not clear has no range,
    # and is not read as anything else either: a wrong range would hide
    # memories from recall, and no range hides none.
    #
    # @example
    #   phrase = PeriodPhrase.find("where was Dave in the last week of August 2023?")
    #   phrase.to_s                          # => "in the last week of August 2023"
    #   phrase.range(now: Time.now)          # 2023-08-25 00:00:00..2023-08-31 23:59:59
    class PeriodPhrase
      # "past" has no position: "the past week of August" is not clear
      POSITIONS = {
        'first' => 1, '1st' => 1, 'second' => 2, '2nd' => 2, 'third' => 3, '3rd' => 3, 'fourth' => 4, '4th' => 4,
        'fifth' => 5, '5th' => 5, 'last' => -1, 'final' => -1, 'latter' => -1, 'past' => nil
      }.freeze

      # Units from small to large. A part is smaller than its period. The
      # smallest and the largest are recognized, but no part has them
      SIZES = {
        'second' => 0, 'minute' => 0, 'hour' => 0, 'night' => 0, 'day' => 1, 'weekend' => 1, 'week' => 2,
        'half' => 2, 'halve' => 2, 'month' => 3, 'quarter' => 4, 'year' => 5
      }.merge(NamedPeriod::WEEKDAYS.to_h { [it, 1] }).freeze

      # A part of a period, or a time counted from a stated date ("last week
      # before January 23")
      PHRASE = /
        \b(?:(?:in|during|on)\s+)?(?<the>the\s+(?:very\s+)?)?
        (?<position>#{POSITIONS.keys.join('|')})\s+
        (?:(?<count>#{Patterns::COUNT})\s+)?(?<part>#{SIZES.keys.sort_by { -it.size }.join('|')})s?\s+
        (?:(?<link>of|in)\s+(?:(?<period>#{PeriodPatterns::PERIOD})|#{PeriodPatterns::VAGUE}|#{PeriodPatterns::DATE})
          |(?:before|after)\s+(?:#{PeriodPatterns::DATE}|#{PeriodPatterns::PERIOD})
          |on\s+(?:the\s+)?#{PeriodPatterns::DATE})
      /ix

      # Words before or after a phrase that make it one end of a longer time
      LEADING  = /\b(?:before|after|until|till|through|to|by|than|and|or|between)\s+\z/i
      TRAILING = /
        \A\s*(?:(?:to|through|until|till)\b|(?:and|or|[-–—])\s*(?:#{PeriodPatterns::PERIOD}|#{PeriodPatterns::DATE}))
      /ix

      # The first phrase in +text+ that names a part of a period
      #
      # @param text [String]
      # @return [PeriodPhrase, nil] also a phrase whose dates are not clear
      def self.find(text)
        position = 0
        while (match = text.match(PHRASE, position))
          phrase = new(match)
          return phrase if phrase.part_of_period?

          position = match.end(0)
        end
      end

      # @param match [MatchData] of PHRASE
      def initialize(match)
        @match = match
        @names = match.named_captures(symbolize_names: true).transform_values { it&.downcase }
      end

      # @return [String] the phrase as it is in the text
      def to_s = @match[0]

      # @return [String] the whole text it was found in
      def text = @match.string

      # @return [String] the text before the phrase
      def pre_match = @match.pre_match

      # @return [Integer] where in the text it starts, as MatchData#begin
      def begin(_group = 0) = @match.begin(0)

      # @param index [Integer] a position in the text
      # @return [Boolean] whether it is in the words before the period
      #   ("the last week" in "the last week of August")
      def part_words?(index) = index.between?(@match.begin(0), @match.end(:part))

      # "last year in August" is not a part of August: it is left to the
      # other patterns
      #
      # @return [Boolean]
      def part_of_period?
        period = NamedPeriod.unit_of(@names)
        return true unless period && @names[:link] == 'in'

        SIZES.fetch(@names[:part]) < SIZES.fetch(period)
      end

      # @return [Boolean] whether the phrase is a time on its own, not one
      #   end of a longer one ("until the last week of May")
      def alone?
        rest = @match.post_match
        !pre_match.match?(LEADING) && !rest.match?(TRAILING) && !self.class.find(rest)
      end

      # @param now [Time] the moment it is measured from, whose zone the range is in
      # @param week_start [Symbol] :sunday or :monday
      # @return [Range<Time>, nil] first to last second; nil when the dates are not clear
      def range(now:, week_start: :sunday)
        return unless clear?

        first, stop = days(now.to_date, week_start)
        Zone.midnight(now, first)..(Zone.midnight(now, stop) - 1) if first
      end

      private

      def clear?
        @names[:period] && position && SIZES.fetch(@names[:part]).between?(1, 4) && !maybe_relative?
      end

      # "last week in August" may be last week, which was in August. "The
      # last week in August" and "last week in August 2023" are not
      def maybe_relative?
        @names.values_at(:position, :link) == %w[last in] && @names.values_at(:the, :year).none?
      end

      # Without a year, this year's unless that part of it is still to come
      #
      # @return [Array(Date, Date), nil]
      def days(today, week_start)
        periods = NamedPeriod.candidates(@names, today, week_start:)
        spans = periods.map { part.days_in(it) }
        return spans.first if periods.one?

        spans.find { |span| span.nil? || span.first <= today }
      end

      def part = PeriodPart.new(position:, count:, unit: @names[:part].sub('halve', 'half'))

      def position = POSITIONS.fetch(@names[:position])

      # @return [Integer] the units counted, 1 without a count
      def count
        case @names[:count]&.squeeze(' ')
        in nil then 1
        in 'few' | 'a few' | 'several' then FEW
        in String => word then WORD_NUMBERS.fetch(word) { word.to_i }
        end
      end
    end
  end
end
