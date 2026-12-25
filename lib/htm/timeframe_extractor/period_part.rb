# frozen_string_literal: true

require_relative 'named_period'

class HTM
  class TimeframeExtractor
    # Which part of a period a phrase means: "the last two weeks", "the
    # second Monday", "the first half"
    #
    # - A week is seven days counted from the start or the end of the period,
    #   which holds the calendar week there too. Counted that way or by the
    #   calendar, weeks in the middle differ by days: those have no dates
    # - A weekend is Saturday and Sunday. One that is only partly in the
    #   period may or may not be the one meant, so it has no dates
    # - Halves of an odd number of days share the middle day
    #
    # @example
    #   PeriodPart.new(position: -1, count: 2, unit: 'week').days_in(august)
    #
    # @!attribute position [Integer] 1 for first, 2 for second, -1 for last
    # @!attribute count [Integer] how many units: 2 in "the last two weeks"
    # @!attribute unit [String] "day", "week", "month", "quarter", "half", "weekend" or a weekday
    PeriodPart = Data.define(:position, :count, :unit) do
      # @param period [NamedPeriod]
      # @return [Array(Date, Date), nil] the first day, and the day after the
      #   last; nil when they are not clear or +period+ has no such part
      def days_in(period)
        days = run? ? run_in(period) : nth(period.spans(unit))
        days if days && definite? && period.hold?(days)
      end

      private

      # Units that several of can follow each other: "the last two weeks"
      def run? = %w[day week month quarter].include?(unit)

      # "the second two weeks" and "the last two Mondays" are not one clear
      # span, nor is a week in the middle
      def definite?
        single = count == 1
        return single unless run?

        position.abs == 1 || (single && unit != 'week')
      end

      # @param spans [Array] the period's spans of this unit
      # @return [Array(Date, Date), nil] nil when there are not that many
      def nth(spans) = spans[position.negative? ? position : position - 1]

      def run_in(period)
        last = position.negative?
        first = last ? after(period.stop, -count) : after(period.first, position - 1)
        [first, after(first, count)]
      end

      # @return [Date] the day +number+ units after +day+
      def after(day, number)
        months = NamedPeriod::MONTHS[unit]
        return day >> (number * months) if months

        day + (number * (unit == 'week' ? 7 : 1))
      end
    end
  end
end
