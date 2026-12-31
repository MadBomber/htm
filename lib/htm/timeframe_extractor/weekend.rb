# frozen_string_literal: true

require 'date'
require_relative 'zone'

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
      def this(now = Time.now) = span(latest_saturday(now.to_date), now)

      # @param count [Integer] weekends back; 1 is "last weekend"
      # @param now [Time]
      # @return [Range<Time>]
      def ago(count, now = Time.now)
        today = now.to_date
        saturday = latest_saturday(today)
        saturday -= 7 if weekend?(today)
        span(saturday - (7 * (count - 1)), now)
      end

      # @param saturday [Date]
      # @param now [Time] whose zone the days are in
      # @return [Range<Time>] Saturday 00:00 .. Sunday 23:59:59
      def span(saturday, now = Time.now) = Zone.midnight(now, saturday)..(Zone.midnight(now, saturday + 2) - 1)

      # @param date [Date]
      # @return [Date] the Saturday of the latest weekend that has begun by +date+
      def latest_saturday(date) = date - ((date.wday + 1) % 7)

      # @param date [Date]
      # @return [Boolean]
      def weekend?(date) = date.saturday? || date.sunday?
    end
  end
end
