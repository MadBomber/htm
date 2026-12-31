# frozen_string_literal: true

require 'date'
require_relative 'zone'

class HTM
  class TimeframeExtractor
    # A count of time units from "last 30 days", "past week" or "3 days ago"
    #
    # @example
    #   UnitSpan.parse("last 30 days")                    # the 30 days up to now
    #   UnitSpan.parse("3 days ago")                      # that whole day
    #   UnitSpan.new(count: 2, unit: 'weeks').ago(week_start: :monday)
    UnitSpan = Data.define(:count, :unit) do
      # @param count [Integer, String] Number of units
      # @param unit [String] Unit name, singular or plural ("day", "Hours")
      def initialize(count:, unit:)
        super(count: Integer(count), unit: unit.downcase.delete_suffix('s'))
      end

      # @return [Integer] Length of the span in seconds
      def seconds = count * unit_seconds

      # The span ending now: "last 30 days" is the 30 days up to this moment
      #
      # @param now [Time]
      # @return [Range<Time>]
      def rolling(now = Time.now) = (now - seconds)..now

      # The whole unit that the moment count units back falls in: "3 days ago"
      # is that day, "2 weeks ago" that week, "an hour ago" that clock hour
      #
      # @param week_start [Symbol] :sunday or :monday
      # @param now [Time]
      # @return [Range<Time>] First to last second of that unit
      def ago(week_start: :sunday, now: Time.now)
        return clock_unit(now - seconds) unless calendar?

        first = first_day(Date.new(now.year, now.month, now.day), week_start)
        Zone.midnight(now, first)..(Zone.midnight(now, next_first(first)) - 1)
      end

      private

      def unit_seconds = TimeframeExtractor::UNIT_SECONDS.fetch(unit)

      def calendar? = %w[day week month year].include?(unit)

      # The second, minute or hour holding moment
      def clock_unit(moment)
        year_to_second = moment.to_a.values_at(5, 4, 3, 2, 1, 0)
        start = Zone.time(moment, *year_to_second.first(UnitSpan::CLOCK_FIELDS.fetch(unit)))
        start..(start + unit_seconds - 1)
      end

      # First day of the calendar unit count units before today
      def first_day(today, week_start)
        case unit
        when 'day'   then today - count
        when 'week'  then week_beginning(today - (7 * count), week_start)
        when 'month' then month_beginning(today << count)
        else Date.new(today.year - count, 1, 1)
        end
      end

      # First day of the next unit after the one beginning on first
      def next_first(first)
        days, months = UnitSpan::STEPS.fetch(unit)
        (first + days) >> months
      end

      def week_beginning(day, week_start) = day - ((day.wday - UnitSpan::WEEK_START_WDAY.fetch(week_start, 0)) % 7)

      def month_beginning(day) = Date.new(day.year, day.month, 1)
    end

    # Matching and the tables UnitSpan uses
    class UnitSpan
      # Whole "(in the) last/past N units" and "(in the) last/past hour|minute|second|day",
      # "(in the) past week|month|year" expressions: windows ending now
      ROLLING = [
        /\A(?:in\s+the\s+)?(?:last|past)\s+(?<count>\d+)\s+(?<unit>#{Patterns::TIME_UNITS})\z/i,
        /\A(?:in\s+the\s+)?(?:(?:last|past)\s+(?<unit>hour|minute|second|day)|past\s+(?<unit>week|month|year))\z/i
      ].freeze

      # A whole "N units ago" expression
      AGO = /\A(?<count>\d+)\s+(?<unit>#{Patterns::TIME_UNITS})\s+ago\z/i

      # Time fields (year first) that fix the start of a clock unit
      CLOCK_FIELDS = { 'hour' => 4, 'minute' => 5, 'second' => 6 }.freeze

      # [days, months] from the start of one calendar unit to the start of the next
      STEPS = { 'day' => [1, 0], 'week' => [7, 0], 'month' => [0, 1], 'year' => [0, 12] }.freeze

      # Day of the week a week starts on, by configured week_start
      WEEK_START_WDAY = { sunday: 0, monday: 1 }.freeze

      # Parses a whole rolling or "ago" expression with counts written as digits
      #
      # @param text [String] e.g. "last 30 days", "past week", "3 days ago"
      # @param week_start [Symbol] :sunday or :monday
      # @param now [Time] the moment the span is counted back from
      # @return [Range<Time>, nil] nil when text is neither kind
      def self.parse(text, week_start: :sunday, now: Time.now)
        rolling = ROLLING.lazy.filter_map { text.match(it) }.first
        match = rolling || text.match(AGO)
        return unless match

        span = from(match)
        rolling ? span.rolling(now) : span.ago(week_start:, now:)
      end

      # Builds a span from a match with a :unit and an optional :count capture
      #
      # @param match [MatchData]
      # @return [UnitSpan]
      def self.from(match)
        new(count: match.names.include?('count') ? match[:count] : 1, unit: match[:unit])
      end
    end
  end
end
