# frozen_string_literal: true

class HTM
  class TimeframeExtractor
    # Times in the zone of the moment a phrase is measured from: "yesterday"
    # asked at a UTC moment is the UTC day before it, and asked at a local
    # moment the local day before it.
    module Zone
      # The fields of a wall-clock time, year first
      FIELDS = %i[year month day hour min sec].freeze

      module_function

      # @param now [Time] whose zone the time is in
      # @param fields [Array<Integer>] year, then any of month, day, hour, minute, second
      # @return [Time]
      def time(now, *fields)
        local?(now) ? Time.new(*fields) : Time.new(*fields, in: zone_of(now))
      end

      # @param now [Time]
      # @param date [Date]
      # @return [Time] the start of +date+ in +now+'s zone
      def midnight(now, date) = time(now, date.year, date.month, date.day)

      # Chronic only knows the local zone, so it is given the local time that
      # reads the same as +now+, and what it returns is put back with #restore
      #
      # @param now [Time]
      # @return [Time] +now+ itself when it is local
      def wall_clock(now) = local?(now) ? now : Time.new(*FIELDS.map { now.public_send(it) })

      # @param now [Time]
      # @param local [Time] a local time, to the second
      # @return [Time] the time that reads the same in +now+'s zone
      def restore(now, local) = local?(now) ? local : time(now, *FIELDS.map { local.public_send(it) })

      # @param now [Time]
      # @return [Boolean] true for a time in the zone Ruby runs in; a UTC time
      #   and one with only an offset are not, even where the clock reads the same
      def local?(now) = !now.utc? && now.zone.is_a?(String) && now.utc_offset == now.getlocal.utc_offset

      # @param now [Time] a time that is not local
      # @return [String, Integer, Object] what Time.new's in: takes: "UTC", a
      #   timezone object, or the offset in seconds
      def zone_of(now)
        return 'UTC' if now.utc?

        zone = now.zone
        zone.nil? || zone.is_a?(String) ? now.utc_offset : zone
      end
    end
  end
end
