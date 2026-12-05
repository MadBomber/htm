# frozen_string_literal: true

class HTM
  # SearchFilters' fields (the class is below)
  SearchFilters = Data.define(:timeframe, :metadata, :time_axis, :as_of, :statuses, :min_confidence)

  # The filters every search applies, beyond its query: a timeframe, a
  # metadata containment, which time axis the timeframe reads, and a point
  # in time the memories must have been valid at.
  #
  # Time axes:
  # - :event (default) - when the memory happened. A node matches a range
  #   when its span [occurred_at, occurred_until] overlaps it, so a digest
  #   covering March is found by a search for mid-March.
  # - :recorded - when HTM stored the node (created_at)
  #
  # as_of keeps only nodes whose state was true at that moment:
  # COALESCE(valid_from, occurred_at) <= as_of, and valid_until NULL or later.
  #
  # statuses keeps only nodes with one of those epistemic statuses;
  # min_confidence keeps nodes rated at least that confident (an unrated
  # node counts as 1.0).
  #
  # @example
  #   filters = HTM::SearchFilters.build(timeframe: range, as_of: Time.utc(2026, 3, 1))
  #   filters.conditions(table_alias: 'n') # => ["(...)", "(...)"]
  #
  class SearchFilters
    # @return [SearchFilters] filters that keep every active node
    def self.none = build

    # build's options and their defaults
    DEFAULTS = { timeframe: nil, metadata: {}.freeze, time_axis: :event, as_of: nil, statuses: nil,
                 min_confidence: nil }.freeze

    # @param options [Hash] any of:
    # @param timeframe [nil, Range, Array<Range>] normalized time range(s)
    # @param metadata [Hash, nil] metadata the node must contain
    # @param time_axis [Symbol, String] :event or :recorded
    # @param as_of [Time, nil] moment the node's state must have been valid
    # @param statuses [Array<String>, nil] epistemic statuses to keep (nil keeps all)
    # @param min_confidence [Float, nil] lowest confidence to keep
    # @return [SearchFilters]
    # @raise [ArgumentError] for an unknown time axis
    def self.build(**options)
      given = DEFAULTS.merge(options)
      new(**given, metadata: given[:metadata] || {}, time_axis: HTM::EventTime.axis!(given[:time_axis]),
                   statuses: given[:statuses]&.map(&:to_s))
    end

    # SQL conditions to AND into a WHERE clause
    #
    # @param table_alias [String, nil] alias of the nodes table
    # @return [Array<String>]
    def conditions(table_alias: nil)
      [
        timeframe_condition(table_alias),
        HTM::SqlBuilder.metadata_condition(metadata, table_alias:),
        as_of_condition(table_alias),
        status_condition(table_alias),
        confidence_condition(table_alias)
      ].compact
    end

    # @return [String] the conditions as an "AND ..." suffix; "" without any
    def and_sql(table_alias: nil) = conditions(table_alias:).map { "AND #{it}" }.join(' ')

    # @return [String] the column results are ordered and aged by
    def time_column = time_axis == :recorded ? 'created_at' : 'occurred_at'

    # @return [Array] values identifying these filters in a cache key
    def cache_key = [timeframe, metadata, time_axis, as_of, statuses, min_confidence]

    private

    def column(table_alias, name) = [table_alias, name].compact.join('.')

    def timeframe_condition(table_alias)
      return if timeframe.nil?

      return HTM::SqlBuilder.timeframe_condition(timeframe, table_alias:, column: 'created_at') if time_axis == :recorded

      ranges = timeframe.is_a?(Range) ? [timeframe] : timeframe
      "(#{ranges.map { span_overlap(table_alias, it) }.join(' OR ')})"
    end

    # The node's event span overlaps +range+
    def span_overlap(table_alias, range)
      db    = HTM.db
      start = column(table_alias, 'occurred_at')
      stop  = "COALESCE(#{column(table_alias, 'occurred_until')}, #{start})"
      "(#{start} <= #{db.literal(range.end.iso8601)} AND #{stop} >= #{db.literal(range.begin.iso8601)})"
    end

    def as_of_condition(table_alias)
      return if as_of.nil?

      moment = HTM.db.literal(as_of.iso8601)
      from   = "COALESCE(#{column(table_alias, 'valid_from')}, #{column(table_alias, 'occurred_at')})"
      until_ = column(table_alias, 'valid_until')
      "(#{from} <= #{moment} AND (#{until_} IS NULL OR #{until_} > #{moment}))"
    end

    def status_condition(table_alias)
      return if statuses.nil? || statuses.empty?

      "#{column(table_alias, 'epistemic_status')} IN (#{statuses.map { HTM.db.literal(it) }.join(', ')})"
    end

    def confidence_condition(table_alias)
      return if min_confidence.nil?

      "COALESCE(#{column(table_alias, 'confidence')}, 1.0) >= #{HTM.db.literal(min_confidence.to_f)}"
    end
  end
end
