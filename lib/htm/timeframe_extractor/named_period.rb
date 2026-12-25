# frozen_string_literal: true

require 'date'

class HTM
  class TimeframeExtractor
    # A month, quarter, year or week that a phrase takes a part of: the
    # "August 2023" of "the last week of August 2023"
    #
    # @!attribute first [Date] its first day
    # @!attribute stop [Date] the day after its last
    # @!attribute unit [String] "week", "month", "quarter" or "year"
    NamedPeriod = Data.define(:first, :stop, :unit) do
      # @param day [Date]
      # @return [Boolean] whether it has started by +day+
      def begun?(day) = first <= day

      # @param span [Array(Date, Date)] a first day, and the day after the last
      # @return [Boolean] whether all of +span+ is in this period
      def hold?(span) = span.first >= first && span.last <= stop

      # Its weekends, halves, or days of one name, in order. A weekend that
      # is only partly in the period is one of them
      #
      # @param part [String] "weekend", "half" or a weekday
      # @return [Array<Array(Date, Date)>] first day and day after the last of each
      def spans(part)
        case part
        when 'half' then halves
        when 'weekend' then each_week(first - 1, 6).map { [it, it + 2] }
        else each_week(first, NamedPeriod::WEEKDAYS.index(part)).map { [it, it + 1] }
        end
      end

      private

      # Two halves; those of an odd number of days share the middle day. The
      # halves of a year are six months each, and a week has none
      def halves
        return [] if unit == 'week'

        length = (stop - first).to_i
        longer, shorter = unit == 'year' ? [first >> 6] * 2 : [first + length.ceildiv(2), first + (length / 2)]
        [[first, longer], [shorter, stop]]
      end

      # The days of one name from +day+ to the end of the period
      def each_week(day, wday) = day.step(stop - 1).select { it.wday == wday }
    end

    # Building named periods from the words that name them
    class NamedPeriod
      WEEKDAYS = %w[sunday monday tuesday wednesday thursday friday saturday].freeze

      # A quarter's name, by its number
      QUARTERS = { 'first' => 1, 'second' => 2, 'third' => 3, 'fourth' => 4, 'last' => 4 }.freeze

      # Which one a relative period is, counted from the current one
      OFFSETS = { 'last' => -1, 'this' => 0, 'next' => 1 }.freeze

      # Months in the units that are made of whole months
      MONTHS = { 'month' => 1, 'quarter' => 3, 'year' => 12 }.freeze

      class << self
        # The periods the names found by PeriodPatterns::PERIOD can mean,
        # latest first. A month or quarter without a year is this year's or,
        # before that, last year's
        #
        # @param names [Hash{Symbol => String, nil}] the named captures, in lower case
        # @param today [Date]
        # @param week_start [Symbol] :sunday or :monday
        # @return [Array<NamedPeriod>] one, when the text says which; else
        #   only those that have begun
        def candidates(names, today, week_start: :sunday)
          case names
          in { offset: String => which, unit: } then [relative(OFFSETS.fetch(which), unit, today, week_start)]
          in { alone: String => year } then [of_months('year', year.to_i)]
          else within_year(names, today)
          end
        end

        # @param names [Hash{Symbol => String, nil}]
        # @return [String, nil] the unit of the period, nil when none is named
        def unit_of(names)
          case names
          in { month: String } then 'month'
          in { quarter: String } then 'quarter'
          in { alone: String } then 'year'
          else names[:unit]
          end
        end

        private

        # A month or quarter of the year given or, without one, of the last two
        def within_year(names, today)
          unit = unit_of(names)
          month = first_month(names)
          current = today.year

          case names
          in { year: String => year } then [of_months(unit, year.to_i, month)]
          in { year_offset: String => which } then [of_months(unit, current + OFFSETS.fetch(which), month)]
          else [current, current - 1].map { of_months(unit, it, month) }.select { it.begun?(today) }
          end
        end

        # @return [Integer] the number of the month it begins in
        def first_month(names)
          case names
          in { month: String => name } then Date::ABBR_MONTHNAMES.index(name[0, 3].capitalize)
          in { quarter: } then (3 * QUARTERS.fetch(quarter) { quarter.to_i }) - 2
          end
        end

        def of_months(unit, year, month = 1)
          first = Date.new(year, month, 1)
          new(first:, stop: first >> MONTHS.fetch(unit), unit:)
        end

        def relative(offset, unit, today, week_start)
          return week(today + (7 * offset), week_start) if unit == 'week'

          months = MONTHS.fetch(unit)
          day = today >> (months * offset)
          month = day.month
          of_months(unit, day.year, month - ((month - 1) % months))
        end

        def week(day, week_start)
          first = day - ((day.wday - UnitSpan::WEEK_START_WDAY.fetch(week_start, 0)) % 7)
          new(first:, stop: first + 7, unit: 'week')
        end
      end
    end
  end
end
