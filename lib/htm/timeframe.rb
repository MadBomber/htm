# frozen_string_literal: true

require 'date'
require 'time'

class HTM
  # Timeframe - Normalizes various timeframe inputs for database queries
  #
  # Handles multiple input types and normalizes them to either:
  # - nil (no timeframe filter)
  # - Range (single time window)
  # - Array<Range> (multiple time windows, OR'd together)
  #
  # @example Various input types
  #   Timeframe.normalize(nil)                    # => nil (no filter)
  #   Timeframe.normalize(Date.today)             # => Range for entire day
  #   Timeframe.normalize(Time.now)               # => Range for entire day
  #   Timeframe.normalize("last week")            # => Range from chronic/extractor
  #   Timeframe.normalize(:auto, query: "...")    # => Extract from query text
  #   Timeframe.normalize(range1..range2)         # => Pass through
  #   Timeframe.normalize([range1, range2])       # => Array of ranges
  #   Timeframe.normalize("yesterday", now: Time.utc(2026, 2, 14)) # => 2026-02-13, UTC
  #
  class Timeframe
    # Result structure for :auto mode
    Result = Struct.new(:timeframe, :query, :extracted, keyword_init: true)

    class << self
      # Normalize a timeframe input to nil, Range, or Array<Range>
      #
      # @param input [nil, Range, Array, Date, DateTime, Time, String, Symbol] Timeframe specification
      # @param query [String, nil] Query text (required when input is :auto)
      # @param now [Time] the moment a relative expression ("last week") is measured from.
      #   Only expressions read it: ISO8601 text, dates, times and ranges say which time they mean
      # @return [nil, Range, Array<Range>] Normalized timeframe
      # @return [Result] When input is :auto, returns Result with :timeframe, :query, :extracted
      #
      def normalize(input, query: nil, now: Time.now)
        case input
        when nil
          nil

        when :auto
          normalize_auto(query, now)

        when Range
          checked_range(input)

        when Array
          normalize_array(input, now)

        when Date
          normalize_date(input)

        when DateTime
          normalize_datetime(input)

        when Time
          normalize_time(input)

        when String
          normalize_string(input, now)

        else
          raise ArgumentError, "Unsupported timeframe type: #{input.class}. " \
                               "Expected nil, Range, Array<Range>, Date, DateTime, Time, String, or :auto"
        end
      end

      # Check if a value is a valid timeframe input
      #
      # @param input [Object] Value to check
      # @return [Boolean]
      #
      def valid?(input)
        case input
        when nil, :auto, Range, Date, DateTime, Time, String
          true
        when Array
          input.all?(Range)
        else
          false
        end
      end

      private

      # Normalize :auto - extract timeframe from query text
      #
      # @param query [String] Query text to parse
      # @param now [Time] the moment it is asked
      # @return [Result] Result with :timeframe, :query (cleaned), :extracted (original expression)
      #
      def normalize_auto(query, now)
        raise ArgumentError, "query is required when timeframe is :auto" if query.nil? || query.strip.empty?

        result = HTM::TimeframeExtractor.extract(query, now:)

        Result.new(
          timeframe: result.timeframe,
          query: result.query,
          extracted: result.original_expression
        )
      end

      # Normalize an array of ranges
      #
      # @param array [Array] Array of Range objects
      # @param now [Time] the moment expressions among them are measured from
      # @return [Array<Range>] Validated array of ranges
      #
      def normalize_array(array, now)
        raise ArgumentError, "Array timeframe cannot be empty" if array.empty?

        array.map do |item|
          case item
          when Range
            checked_range(item)
          when Date
            normalize_date(item)
          when DateTime
            normalize_datetime(item)
          when Time
            normalize_time(item)
          when String
            normalize_string(item, now)
          else
            raise ArgumentError, "Array elements must be Range, Date, DateTime, Time, or String. Got: #{item.class}"
          end
        end
      end

      # Normalize a Date to a Range spanning the entire day
      #
      # @param date [Date] Date to normalize
      # @return [Range] Time range for entire day
      #
      def normalize_date(date)
        # Convert Date to Time at beginning of day in local timezone
        day_range(date.year, date.month, date.day)
      end

      # Normalize a DateTime to a Range spanning the entire day
      #
      # @param datetime [DateTime] DateTime to normalize
      # @return [Range] Time range for entire day containing this moment
      #
      def normalize_datetime(datetime)
        # Extract date portion and create full day range
        normalize_date(datetime.to_date)
      end

      # Normalize a Time to a Range spanning the entire day
      #
      # @param time [Time] Time to normalize
      # @return [Range] Time range for entire day containing this moment
      #
      def normalize_time(time)
        day_range(time.year, time.month, time.day, time.utc_offset)
      end

      # A Range from the first to the last second of a day
      #
      # @param year [Integer]
      # @param month [Integer]
      # @param day [Integer]
      # @param utc_offset [Integer, nil] seconds east of UTC; nil for local time
      # @return [Range<Time>]
      #
      def day_range(year, month, day, utc_offset = nil)
        Time.new(year, month, day, 0, 0, 0, utc_offset)..Time.new(year, month, day, 23, 59, 59, utc_offset)
      end

      # Normalize a String: an ISO8601 date (that day), an ISO8601
      # "start..end" range, or a natural language expression ("last 30
      # days", "3 days ago", "March 3, 2025")
      #
      # @param string [String] Timeframe text; blank means no filter
      # @param now [Time] the moment an expression is measured from
      # @return [Range, nil] Parsed timeframe, nil for a blank string
      # @raise [HTM::ValidationError] if the string is not a timeframe HTM understands
      #
      def normalize_string(string, now)
        text = string.to_s.strip
        return nil if text.empty?
        return iso_date_range(text) if text.match?(/\A\d{4}-\d{2}-\d{2}\z/)
        return iso_range(text) if text.include?('..')

        as_range(HTM::TimeframeExtractor.extract(text, now:).timeframe || HTM::TimeframeExtractor.parse(text, now:)) or
          raise HTM::ValidationError, "Unrecognized timeframe: #{text.inspect}. Try \"today\", \"last week\", " \
                                      "\"last 30 days\", \"3 days ago\", \"2026-03-01\" or \"2026-03-01..2026-03-31\""
      end

      # @param text [String] "YYYY-MM-DD"
      # @return [Range] That whole day
      # @raise [HTM::ValidationError] for an impossible date
      def iso_date_range(text)
        normalize_date(Date.iso8601(text))
      rescue Date::Error
        raise HTM::ValidationError, "Invalid date in timeframe: #{text.inspect}"
      end

      # @param text [String] "start..end", each side an ISO8601 date or time;
      #   a date side covers its whole day
      # @return [Range]
      # @raise [HTM::ValidationError] if either side does not parse
      def iso_range(text)
        first, last = text.split('..', 2).map { iso_span(it.strip) }
        first.begin..last.end
      rescue ArgumentError
        raise HTM::ValidationError, "Invalid timeframe range: #{text.inspect}. Use ISO8601, e.g. 2026-03-01..2026-03-31"
      end

      # @param value [String] ISO8601 date or time
      # @return [Range] The whole day for a date, a single moment for a time
      # @raise [ArgumentError] if value is not ISO8601
      def iso_span(value)
        return normalize_date(Date.iso8601(value)) if value.match?(/\A\d{4}-\d{2}-\d{2}\z/)

        moment = Time.iso8601(value)
        moment..moment
      end

      # A parsed expression as a Range: a single moment means its whole day
      #
      # @param value [Range, Time, nil]
      # @return [Range, nil]
      def as_range(value)
        value.is_a?(Time) ? normalize_time(value) : value
      end

      # A Range input, checked and made inclusive: searches include a
      # range's end, so an exclusive range (a...b) ends a microsecond
      # (PostgreSQL's resolution) before b. A Date at its end means that
      # whole day.
      #
      # @param range [Range]
      # @return [Range] +range+ itself unless it excludes its end or ends with a Date
      # @raise [ArgumentError] unless both ends convert to a Time
      def checked_range(range)
        first = range.begin
        last  = range.end
        unless time_compatible?(first) && time_compatible?(last)
          raise ArgumentError, "Range must have Time-compatible begin and end values"
        end
        exclusive = range.exclude_end?
        return range unless exclusive || last.instance_of?(Date)

        first.to_time..(exclusive ? last.to_time - 0.000001 : normalize_date(last).end)
      end

      # @param value [Object]
      # @return [Boolean] whether value converts to a Time (has a public #to_time)
      def time_compatible?(value)
        value.public_method(:to_time)
        true
      rescue NameError
        false
      end
    end
  end
end
