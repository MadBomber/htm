# frozen_string_literal: true

class HTM
  # The time zone Ruby runs in, by the name PostgreSQL knows it by
  #
  # Timeframes such as "2024-01-01" are read on Ruby's clock, while a database
  # session has a zone of its own. SQL that sorts moments into days or years
  # has to use Ruby's, or it puts a memory in another year than the timeframe
  # that finds it. Ruby does not tell the name of its zone, only the offset at
  # a given moment, so the name is the one whose offsets agree.
  module ClockZone
    # Years whose offsets are compared, in January and in July
    YEARS = (2000..2037)

    # Where a machine says which zone it is in
    LOCALTIME = '/etc/localtime'

    # Zones whose offset agrees with Ruby's at every sample, the preferred names first
    SAME_CLOCK_SQL = <<~SQL
      SELECT zones.name FROM pg_timezone_names zones
      WHERE NOT EXISTS (
        SELECT 1 FROM unnest(:moments, :offsets) AS sample(moment, seconds)
        WHERE extract(epoch FROM (to_timestamp(sample.moment) AT TIME ZONE zones.name) - (to_timestamp(sample.moment) AT TIME ZONE 'UTC'))
              <> sample.seconds
      )
      ORDER BY array_position(:preferred, zones.name), zones.name LIMIT 1
    SQL

    @local = {}

    class << self
      # @return [String] the zone Ruby runs in; looked up once for each value of ENV['TZ']
      def local = @local[ENV.fetch('TZ', nil)] ||= found || fixed

      # @param name [String, Symbol]
      # @return [String] the name as PostgreSQL writes it
      # @raise [HTM::ValidationError] for a zone PostgreSQL does not know by name
      def name!(name)
        names.fetch(name.to_s.downcase) { raise HTM::ValidationError, "unknown time zone: #{name.inspect} (expected a name such as \"Europe/Berlin\")" }
      end

      private

      # @return [Hash{String => String}] lower-cased name => name
      def names = @names ||= HTM.db.from(:pg_timezone_names).select_map(:name).to_h { [it.downcase, it] }

      # @return [String, nil]
      def found
        samples = YEARS.flat_map { |year| [Time.utc(year, 1), Time.utc(year, 7)] }
        HTM.db.fetch(SAME_CLOCK_SQL, moments: Sequel.pg_array(samples.map(&:to_i), :bigint), preferred: Sequel.pg_array(preferred, :text),
                                     offsets: Sequel.pg_array(samples.map { it.getlocal.utc_offset }, :integer)).get(:name)
      end

      # @return [Array<String>] the names the environment and the machine give the zone
      def preferred
        linked = File.realpath(LOCALTIME)[%r{zoneinfo[^/]*/(.+)}, 1] if File.exist?(LOCALTIME)
        [ENV.fetch('TZ', nil)&.delete_prefix(':'), linked, 'UTC'].compact
      end

      # The offset of today, for a clock no zone keeps. PostgreSQL counts the
      # hours of such a zone west of Greenwich.
      #
      # @return [String]
      def fixed
        offset = Time.now.utc_offset
        hours, seconds = offset.abs.divmod(3600)
        "<local>#{'-' if offset.positive?}#{hours}:#{seconds / 60}"
      end
    end
  end
end
