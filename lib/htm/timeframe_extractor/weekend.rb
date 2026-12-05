# frozen_string_literal: true

require 'date'

class HTM
  class TimeframeExtractor
    # Weekend phrases, resolved looking back from +now+ (recall asks about
    # the past). Every span runs Saturday 00:00 through Sunday 23:59:59.
    #
    # - "this weekend": the weekend in progress; Monday to Friday, the one
    #   that just ended
    # - "last weekend" (1 weekend ago) and "N weekends ago": counted back
    #   from the latest weekend that has ended, so on a Saturday or Sunday
    #   "last weekend" is the one before the weekend in progress
    module Weekend
      module_function

      # @param now [Time]
      # @return [Range<Time>] the "this weekend" span
      def this(now = Time.now) = span(latest_saturday(now.to_date))

      # @param count [Integer] weekends back; 1 is "last weekend"
      # @param now [Time]
      # @return [Range<Time>]
      def ago(count, now = Time.now)
        today = now.to_date
        saturday = latest_saturday(today)
        saturday -= 7 if weekend?(today)
        span(saturday - (7 * (count - 1)))
      end

      # @param saturday [Date]
      # @return [Range<Time>] Saturday 00:00 .. Sunday 23:59:59 (local time)
      def span(saturday)
        sunday = saturday + 1
        Time.new(saturday.year, saturday.month, saturday.day)..Time.new(sunday.year, sunday.month, sunday.day, 23, 59, 59)
      end

      # @param date [Date]
      # @return [Date] the Saturday of the latest weekend that has begun by +date+
      def latest_saturday(date) = date - ((date.wday + 1) % 7)

      # @param date [Date]
      # @return [Boolean]
      def weekend?(date) = date.saturday? || date.sunday?
    end
  end
end
