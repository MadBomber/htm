# frozen_string_literal: true

require_relative 'namespace'

class HTM
  # SearchFilters' fields (the class is below)
  SearchFilters = Data.define(:timeframe, :metadata, :time_axis, :as_of, :statuses, :min_confidence, :entity_scope,
                              :now, :not_after, :session, :tag_scope, :distinct)

  # The filters every search applies, beyond its query: a timeframe,
  # metadata values (see HTM::SqlBuilder.metadata_condition), which time axis
  # the timeframe reads, and a point in time the memories must have been valid at.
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
  # not_after keeps only nodes whose time on the time axis (occurred_at or
  # created_at) is at or before that moment. now filters nothing: it is the
  # moment relevance scoring measures a node's age from (nil: the current time).
  # HTM#recall(now:) sets both, not_after only when it is given no timeframe.
  #
  # statuses keeps only nodes with one of those epistemic statuses;
  # min_confidence keeps nodes rated at least that confident (an unrated
  # node counts as 1.0).
  #
  # entity, entities, entity_match and entity_type keep only nodes that
  # mention those entities (see HTM::EntityScope, which build resolves them
  # into): a name, an alias, an id or an Entity each stand for the entity and
  # everything merged into it, and a name nobody knows matches no node.
  #
  # tags and tag_match keep only nodes under those tags (see HTM::TagScope,
  # which build resolves them into).
  #
  # session keeps only nodes remembered in that session, or in one of several.
  #
  # distinct names a top-level metadata key whose value tells documents apart
  # that are stored as several nodes. It keeps only the nodes that have the
  # key (null is no value), and every search then gives one node per value,
  # the best one, and counts values instead of nodes. A value is compared as
  # a whole and with its JSON type: 5 and "5" are two documents.
  #
  # Every search is also limited to the namespaces read at the moment the
  # conditions are made (see HTM::Namespace); that is not an option.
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
                 min_confidence: nil, entity: nil, entities: nil, entity_match: :any, entity_type: nil,
                 now: nil, not_after: nil, session: nil, tags: nil, tag_match: :any, distinct: nil }.freeze

    # The options build resolves into entity_scope
    ENTITY_OPTIONS = %i[entity entities entity_match entity_type].freeze

    # The options build resolves into tag_scope
    TAG_OPTIONS = %i[tags tag_match].freeze

    # What #without can leave out besides one metadata key
    RELAXED = {
      tags: ->(_filters) { { tag_scope: HTM::TagScope::NONE } },
      time: ->(_filters) { { timeframe: nil } },
      entities: ->(filters) { { entity_scope: filters.entity_scope.without_entities } },
      entity_type: ->(filters) { { entity_scope: filters.entity_scope.of_types([]) } }
    }.freeze

    # @param options [Hash] any of:
    # @param timeframe [nil, Range, Array<Range>] normalized time range(s)
    # @param metadata [Hash, nil] metadata the node must have; an Array value means one of its values
    # @param time_axis [Symbol, String] :event or :recorded
    # @param as_of [Time, nil] moment the node's state must have been valid
    # @param statuses [Array<String>, nil] epistemic statuses to keep (nil keeps all)
    # @param min_confidence [Float, nil] lowest confidence to keep
    # @param entity [HTM::Models::Entity, Integer, String, nil] entity the node must mention
    # @param entities [Array, nil] several such entities
    # @param entity_match [Symbol] :any (default) or :all of the entities
    # @param entity_type [String, Symbol, Array, nil] type(s) of entity the node must mention
    # @param now [Time, nil] moment relevance scoring measures ages from
    # @param not_after [Time, nil] latest time, on the time axis, a node may have
    # @param session [String, Array<String>, nil] session(s) the node was remembered in
    # @param tags [Array<String>, nil] tags the node must be under
    # @param tag_match [Symbol] :any (default) or :all of the tags
    # @param distinct [String, nil] metadata key whose values are the documents
    # @return [SearchFilters]
    # @raise [ArgumentError] for an unknown time axis
    # @raise [HTM::ValidationError] for an unknown entity_match or tag_match, or a malformed entity_type
    def self.build(**options)
      given = DEFAULTS.merge(options)
      new(**given.except(*ENTITY_OPTIONS, *TAG_OPTIONS),
          metadata: given[:metadata] || {}, time_axis: HTM::EventTime.axis!(given[:time_axis]), statuses: given[:statuses]&.map(&:to_s),
          entity_scope: HTM::EntityScope.build(**given.slice(*ENTITY_OPTIONS)),
          tag_scope: HTM::TagScope.build(**given.slice(*TAG_OPTIONS)))
    end

    # SQL conditions to AND into a WHERE clause
    #
    # @param table_alias [String, nil] alias of the nodes table
    # @return [Array<String>]
    def conditions(table_alias: nil)
      [
        timeframe_condition(table_alias),
        not_after_condition(table_alias),
        HTM::SqlBuilder.metadata_condition(metadata, table_alias:),
        as_of_condition(table_alias),
        status_condition(table_alias),
        confidence_condition(table_alias),
        session_condition(table_alias),
        distinct_condition(table_alias),
        *[entity_scope, tag_scope].flat_map { it.conditions(column(table_alias || 'nodes', 'id')) },
        HTM::Namespace.sql(table_alias)
      ].compact
    end

    # @return [String] the conditions as an "AND ..." suffix
    def and_sql(table_alias: nil) = conditions(table_alias:).map { "AND #{it}" }.join(' ')

    # @return [String] the column results are ordered and aged by
    def time_column = time_axis == :recorded ? 'created_at' : 'occurred_at'

    # @return [Array] values identifying these filters in a cache key; now and
    #   not_after to the microsecond (the cache reads a Time to the second)
    def cache_key
      [timeframe, metadata, time_axis, as_of, statuses, min_confidence, entity_scope.cache_key, now&.iso8601(6), not_after&.iso8601(6),
       session, tag_scope.cache_key, distinct]
    end

    # What the nodes of one document have in common. As text in byte order it
    # sorts several times faster than as jsonb.
    #
    # @param table_alias [String, nil] alias of the nodes table
    # @return [String, nil] SQL expression; nil without distinct
    def document_sql(table_alias: nil)
      "(#{document_value(table_alias)})::text COLLATE \"C\"" if distinct
    end

    # @param table_alias [String, nil] alias of the nodes table
    # @return [String] SQL expression for the value of the metadata key distinct names, as jsonb
    def document_value(table_alias = nil) = "#{column(table_alias, 'metadata')} -> #{HTM.db.literal(distinct)}"

    # These filters with one of them off
    #
    # @param filter [Symbol] :tags, :time (the timeframe), :entities or :entity_type
    # @return [SearchFilters]
    # @raise [KeyError] for any other
    def without(filter) = with(**RELAXED.fetch(filter).call(self))

    # These filters without what they ask of one metadata key
    #
    # @param key [String, Symbol]
    # @return [SearchFilters]
    def without_metadata(key) = with(metadata: metadata.reject { |name, _| name.to_s == key.to_s })

    # A dataset of nodes narrowed by these filters
    #
    # @param dataset [Sequel::Dataset] of nodes, the table unaliased
    # @return [Sequel::Dataset]
    def apply(dataset) = conditions(table_alias: 'nodes').reduce(dataset) { |scope, condition| scope.where(Sequel.lit(condition)) }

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

    def not_after_condition(table_alias)
      return if not_after.nil?

      "(#{column(table_alias, time_column)} <= #{HTM.db.literal(not_after.iso8601(6))})"
    end

    def as_of_condition(table_alias)
      return if as_of.nil?

      moment = HTM.db.literal(as_of.iso8601)
      from   = "COALESCE(#{column(table_alias, 'valid_from')}, #{column(table_alias, 'occurred_at')})"
      until_ = column(table_alias, 'valid_until')
      "(#{from} <= #{moment} AND (#{until_} IS NULL OR #{until_} > #{moment}))"
    end

    def session_condition(table_alias)
      return if session.nil?

      "#{column(table_alias, 'session_id')} IN (#{Array(session).map { HTM.db.literal(it) }.join(', ')})"
    end

    def distinct_condition(table_alias)
      "(#{document_value(table_alias)}) <> 'null'::jsonb" if distinct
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
