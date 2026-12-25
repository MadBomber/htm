# frozen_string_literal: true

require 'date'
require 'time'

class HTM
  # The recall log: an optional record of which query returned which memories
  #
  # Off by default. While recall_log.enabled is set, every HTM#recall writes
  # one row: the query, the options that narrowed it, the robot, and the ids
  # of the nodes returned with their scores. No memory content is copied.
  #
  #   HTM.configure { |config| config.recall_log.enabled = true }
  #   htm.recall("pgvector index limits", strategy: :hybrid)
  #   HTM::RecallLog.recent(limit: 5)   # the last recalls, newest first
  #   HTM::RecallLog.for_node(42)       # the recalls that returned node 42
  #
  # With the setting off, .record returns at once: no write and no query.
  # A write that fails is logged as a warning and never raised, so a recall
  # cannot fail because of its log.
  #
  # The log is kept small by two limits, each turned off with 0:
  # recall_log.max_rows (newest rows kept) and recall_log.max_age_days. They
  # are applied once every recall_log.prune_every logged recalls, decided
  # from the id of the row just written, so no counter is kept and most
  # recalls only insert.
  #
  module RecallLog
    # Score columns of a recall row, by strategy: hybrid, vector, fulltext
    SCORE_KEYS = %w[rrf_score similarity rank].freeze

    # Most entries .recent and .for_node return
    MAX_ENTRIES = 1000

    SECONDS_PER_DAY = 86_400

    class << self
      # @return [Object] the recall_log section of the configuration
      def settings = HTM.config.recall_log

      # @return [Boolean] true while recalls are logged
      def enabled? = settings.enabled == true

      # Log one recall; does nothing unless enabled, and never raises
      #
      # @param query [String] the topic given to recall
      # @param strategy [Symbol, String] the search strategy
      # @param filters [Hash] the recall options to keep (any values: see .jsonable)
      # @param robot_id [Integer, nil] the robot that recalled
      # @param rows [Array<Hash>] the rows recall returned (string keys, with 'id')
      # @return [HTM::Models::RecallLog, nil] the row written; nil when the log
      #   is off or the write failed
      #
      def record(query:, strategy:, filters:, robot_id:, rows:)
        return unless enabled?

        entry = guarded('written') { write(query:, strategy:, filters:, robot_id:, rows:) }
        guarded('pruned') { prune! if prune_due?(entry.id) } if entry
        entry
      end

      # Run the block; an error it raises is logged as a warning, not raised
      #
      # @param action [String] what the block does to the log, for the warning ("written", "pruned")
      # @return [Object, nil] the block's value; nil when it raised
      #
      def guarded(action)
        yield
      rescue StandardError => e
        HTM.logger.warn("Recall log not #{action}: #{e.class}: #{e.message}")
        nil
      end

      # Insert the row, in a savepoint so that a failure leaves a caller's
      # transaction usable
      #
      # @return [HTM::Models::RecallLog]
      #
      def write(query:, strategy:, filters:, robot_id:, rows:)
        results = results_of(rows)
        HTM.db.transaction(savepoint: true) do
          HTM::Models::RecallLog.create(
            query: query.to_s, strategy: strategy.to_s, robot_id:, result_count: results.size,
            filters: Sequel.pg_jsonb(jsonable(filters)), results: Sequel.pg_jsonb(results),
            node_ids: Sequel.pg_array(results.map { it['id'] }, :bigint)
          )
        end
      end

      # @param rows [Array<Hash>] recall rows
      # @return [Array<Hash>] { 'id' =>, 'score' =>, 'relevance' => } of each
      #   row, without the keys it has no value for; nothing else of a row is kept
      #
      def results_of(rows)
        rows.map { { 'id' => it['id'].to_i, 'score' => score_of(it), 'relevance' => it['relevance']&.to_f }.compact }
      end

      # @param row [Hash] recall row
      # @return [Float, nil] the score of the strategy that found it (see SCORE_KEYS)
      #
      def score_of(row) = row.values_at(*SCORE_KEYS).compact.first&.to_f

      # A value as JSON can hold it: Hash keys and Symbols as Strings, times
      # as ISO8601, a Range as "begin..end", a model as its id
      #
      # @param value [Object]
      # @return [Hash, Array, String, Numeric, Boolean, nil]
      #
      def jsonable(value)
        case value
        when Hash then value.to_h { |key, item| [key.to_s, jsonable(item)] }
        when Array then value.map { jsonable(it) }
        when Range then "#{jsonable(value.begin)}#{value.exclude_end? ? '...' : '..'}#{jsonable(value.end)}"
        when Time, Date then value.iso8601
        when Sequel::Model then value.pk
        when String, Numeric, true, false, nil then value
        else value.to_s
        end
      end

      # @param id [Integer] id of the row just written
      # @param every [Integer] prune once per this many rows (0: never)
      # @return [Boolean] true when it is this row's turn to prune
      #
      def prune_due?(id, every = settings.prune_every.to_i) = every.positive? && (id % every).zero?

      # Apply both retention limits now, to the rows of every namespace: they
      # bound the size of the table
      #
      # @param max_rows [Integer] newest rows to keep (0: no limit)
      # @param max_age_days [Numeric] days to keep a row (0: no limit)
      # @param now [Time] the moment ages are measured from
      # @return [Integer] rows deleted
      #
      def prune!(max_rows: settings.max_rows, max_age_days: settings.max_age_days, now: Time.now)
        prune_rows(max_rows) + prune_age(max_age_days, now)
      end

      # @param max_rows [Integer] newest rows to keep (0 or less: no limit)
      # @return [Integer] rows deleted
      #
      def prune_rows(max_rows)
        keep = max_rows.to_i
        keep.positive? ? HTM::Models::RecallLog.across_namespaces.beyond_newest(keep).delete : 0
      end

      # @param max_age_days [Numeric] days to keep a row (0 or less: no limit)
      # @param now [Time] the moment ages are measured from
      # @return [Integer] rows deleted
      #
      def prune_age(max_age_days, now = Time.now)
        days = max_age_days.to_f
        days.positive? ? HTM::Models::RecallLog.across_namespaces.older_than(now - (days * SECONDS_PER_DAY)).delete : 0
      end

      # The latest recalls, newest first
      #
      # @param limit [Integer] entries at most (capped at MAX_ENTRIES)
      # @param robot_id [Integer, nil] only this robot's recalls
      # @return [Array<Hash>] see .entry
      #
      def recent(limit: 20, robot_id: nil)
        logs = HTM::Models::RecallLog.newest_first
        logs = logs.by_robot(robot_id) if robot_id
        entries(logs, limit)
      end

      # The recalls that returned a node, newest first
      #
      # @param node_id [Integer]
      # @param limit [Integer] entries at most (capped at MAX_ENTRIES)
      # @return [Array<Hash>] see .entry; each also has rank: (the node's
      #   1-based position in that recall's results) and score: (its score there)
      #
      def for_node(node_id, limit: 20)
        id = node_id.to_i
        entries(HTM::Models::RecallLog.with_node(id).newest_first, limit).map { it.merge(position(it, id)) }
      end

      # @param logs [Sequel::Dataset] recall_logs rows
      # @param limit [Integer]
      # @return [Array<Hash>] see .entry
      #
      def entries(logs, limit)
        logs.limit(limit.to_i.clamp(1, MAX_ENTRIES)).eager(:robot).all.map { entry(it) }
      end

      # @param log [HTM::Models::RecallLog]
      # @return [Hash] { id:, query:, strategy:, filters: (Hash, string keys),
      #   robot_id:, robot: (its name, or nil), results: ([{ 'id' =>, 'score' => }]),
      #   node_ids:, result_count:, created_at: (Time) }
      #
      def entry(log)
        { id: log.id, query: log.query, strategy: log.strategy, filters: log.filters.to_h, robot_id: log.robot_id,
          robot: log.robot&.name, results: log.results.to_a.map(&:to_h), node_ids: log.node_ids.to_a,
          result_count: log.result_count, created_at: log.created_at }
      end

      # @param entry [Hash] see .entry
      # @param node_id [Integer] a node the recall returned
      # @return [Hash] rank: and score: of the node in the entry's results
      #
      def position(entry, node_id)
        index = entry[:node_ids].index(node_id)
        { rank: index && (index + 1), score: index && entry[:results][index]['score'] }
      end
    end
  end
end
