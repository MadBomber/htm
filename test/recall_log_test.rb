# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'
require 'json'
require 'minitest/mock'
require 'htm/node_view'

# HTM::RecallLog's pure helpers and HTM::RecallQuery's part in the log: no database
class RecallLogUnitTest < Minitest::Test
  Log = HTM::RecallLog

  def teardown = reset_htm_configuration

  def test_the_log_is_off_by_default_with_both_retention_limits_set
    settings = HTM.config.recall_log

    refute Log.enabled?
    assert_equal [false, 10_000, 90, 100], [settings.enabled, settings.max_rows, settings.max_age_days, settings.prune_every]
  end

  def test_enabled_follows_the_setting
    HTM.configure { it.recall_log.enabled = true }

    assert Log.enabled?
  end

  def test_results_keep_ids_and_scores_and_nothing_else
    rows = [{ 'id' => '7', 'content' => 'secret', 'rrf_score' => 0.03, 'similarity' => 0.9, 'tags' => ['a'] },
            { 'id' => 8, 'content' => 'secret', 'rank' => 1.2, 'relevance' => 6.5 },
            { 'id' => 9, 'content' => 'secret', 'history_note' => '(superseded)' }]

    assert_equal [{ 'id' => 7, 'score' => 0.03 }, { 'id' => 8, 'score' => 1.2, 'relevance' => 6.5 }, { 'id' => 9 }], Log.results_of(rows)
  end

  def test_score_of_reads_the_score_of_the_strategy
    assert_in_delta 0.03, Log.score_of({ 'rrf_score' => 0.03, 'similarity' => 0.9 })
    assert_in_delta 0.9, Log.score_of({ 'similarity' => 0.9 })
    assert_in_delta 1.2, Log.score_of({ 'rank' => 1.2 })
    assert_nil Log.score_of({ 'id' => 1 })
  end

  def test_jsonable_turns_any_filter_value_into_json
    from  = Time.utc(2026, 1, 2, 3, 4, 5)
    value = { timeframe: from..Time.utc(2026, 1, 3), status: %i[asserted], day: Date.new(2026, 1, 2), open: (1...3),
              metadata: { 'team' => :sales, depth: 2, ok: true, none: nil }, other: Object }

    assert_equal({ 'timeframe' => '2026-01-02T03:04:05Z..2026-01-03T00:00:00Z', 'status' => ['asserted'], 'day' => '2026-01-02',
                   'open' => '1...3', 'metadata' => { 'team' => 'sales', 'depth' => 2, 'ok' => true, 'none' => nil },
                   'other' => 'Object' }, Log.jsonable(value))
    assert_equal Log.jsonable(value), JSON.parse(JSON.generate(Log.jsonable(value)))
  end

  def test_prune_is_due_once_every_so_many_rows
    assert Log.prune_due?(200, 100)
    refute Log.prune_due?(201, 100)
    assert Log.prune_due?(7, 1)
    refute Log.prune_due?(100, 0)
    assert Log.prune_due?(300)
  end

  def test_a_limit_of_zero_prunes_nothing_and_asks_nothing
    assert_equal 0, Log.prune_rows(0)
    assert_equal 0, Log.prune_age(0)
    assert_equal 0, Log.prune!(max_rows: 0, max_age_days: 0)
  end

  def test_record_does_nothing_while_the_log_is_off
    Log.stub(:write, ->(**) { flunk 'wrote to the recall log while it is off' }) do
      assert_nil Log.record(query: 'q', strategy: :fulltext, filters: {}, robot_id: 1, rows: [{ 'id' => 1 }])
    end
  end

  def test_log_filters_are_the_options_that_were_set
    plain  = HTM::RecallQuery.build('topic', raw: true, explain: true, strategy: :hybrid)
    narrow = HTM::RecallQuery.build('topic', limit: 5, timeframe: 'last week', metadata: { team: 'sales' }, entity: 'Globex',
                                             status: :asserted, with_relevance: true)

    assert_empty plain.log_filters
    assert_equal({ limit: 5, timeframe: 'last week', metadata: { team: 'sales' }, entity: 'Globex', status: ['asserted'],
                   with_relevance: true }, narrow.log_filters)
  end

  def test_unset_is_the_default_nil_or_empty
    assert HTM::RecallQuery.unset?(:limit, 20)
    assert HTM::RecallQuery.unset?(:status, nil)
    assert HTM::RecallQuery.unset?(:entity_type, [])
    assert HTM::RecallQuery.unset?(:metadata, {})
    refute HTM::RecallQuery.unset?(:limit, 5)
    refute HTM::RecallQuery.unset?(:include_history, true)
  end

  def test_a_query_does_not_touch_the_log_while_it_is_off
    query = HTM::RecallQuery.build('topic')

    Log.stub(:record, ->(**) { flunk 'recorded while the log is off' }) do
      assert_nil query.log([{ 'id' => 1 }], robot_id: 1)
    end
  end

  def test_a_query_hands_its_recall_to_the_log_when_it_is_on
    HTM.configure { it.recall_log.enabled = true }
    query = HTM::RecallQuery.build('topic', strategy: :hybrid, limit: 3)
    given = nil

    Log.stub(:record, ->(**fields) { given = fields }) { query.log([{ 'id' => 1 }], robot_id: 9) }

    assert_equal({ query: 'topic', strategy: :hybrid, filters: { limit: 3 }, robot_id: 9, rows: [{ 'id' => 1 }] }, given)
  end

  def test_position_is_the_rank_and_score_of_a_node_in_an_entry
    entry = { node_ids: [4, 9], results: [{ 'id' => 4, 'score' => 0.5 }, { 'id' => 9 }] }

    assert_equal({ rank: 1, score: 0.5 }, Log.position(entry, 4))
    assert_equal({ rank: 2, score: nil }, Log.position(entry, 9))
    assert_equal({ rank: nil, score: nil }, Log.position(entry, 5))
  end
end

# The recall log against the database
class RecallLogTest < Minitest::Test
  include EntityTestSupport

  Log = HTM::RecallLog

  # Collects the SQL statements Sequel logs
  class Statements
    attr_reader :all

    def initialize = @all = []
    def info(sql) = @all << sql
    def debug(*) = nil
    def warn(*) = nil
    def error(*) = nil
  end

  # Collects the warnings HTM logs
  class Warnings
    attr_reader :all

    def initialize = @all = []
    def warn(message) = @all << message
    def info(*) = nil
    def debug(*) = nil
    def error(*) = nil
  end

  def setup
    super
    HTM::Models::RecallLog.dataset.delete
    @htm     = HTM.new(robot_name: "recall-log-#{@marker}")
    @first   = @htm.remember("Sparsevec index limits for travel #{@marker}")
    @second  = @htm.remember("Sparsevec index limits again #{@marker}")
    @content = "index limits"
    @htm.long_term_memory.clear_cache!
  end

  def teardown
    if database_available? && @marker
      HTM::Models::RecallLog.dataset.delete
      HTM::Models::Robot.where(name: "recall-log-#{@marker}").delete
    end
    super
  end

  def test_off_by_default_recall_writes_and_asks_nothing
    statements = sql_of { refute_empty @htm.recall('sparsevec index limits', strategy: :hybrid) }

    assert_equal 0, HTM::Models::RecallLog.count
    assert_empty statements.grep(/recall_logs/)
    refute_empty statements
  end

  def test_on_one_row_per_recall_with_query_filters_robot_and_strategy
    log_on
    rows = @htm.recall('sparsevec index limits', strategy: :hybrid, limit: 7, raw: true, metadata: {}, timeframe: 'last week')

    entry = Log.recent.first

    assert_equal 1, HTM::Models::RecallLog.count
    assert_equal ['sparsevec index limits', 'hybrid', @htm.robot_id, "recall-log-#{@marker}"],
                 entry.values_at(:query, :strategy, :robot_id, :robot)
    assert_equal({ 'limit' => 7, 'timeframe' => 'last week' }, entry[:filters])
    assert_equal rows.map { it['id'] }, entry[:node_ids]
    assert_equal rows.size, entry[:result_count]
    assert_instance_of Time, entry[:created_at]
  end

  def test_on_ids_and_scores_are_recorded_but_no_content
    log_on
    rows = @htm.recall('sparsevec index limits', strategy: :hybrid, raw: true)
    logged = HTM.db[:recall_logs].first

    assert_equal(rows.map { { 'id' => it['id'], 'score' => it['rrf_score'] } }, Log.recent.first[:results])
    assert_includes rows.map { it['id'] }, @first
    assert_equal %i[id robot_id query strategy filters results node_ids result_count created_at namespace], logged.keys
    refute_includes logged.values.join(' '), @marker
    refute_includes logged.values_at(:filters, :results, :node_ids).join(' '), @content
  end

  def test_every_strategy_and_relevance_log_their_scores
    log_on
    @htm.recall('sparsevec index limits', strategy: :vector)
    @htm.recall('sparsevec index limits', strategy: :fulltext)
    @htm.recall('sparsevec index limits', with_relevance: true)
    relevance, fulltext, vector = Log.recent

    assert_equal(%w[vector fulltext fulltext], [vector, fulltext, relevance].map { it[:strategy] })
    assert([vector, fulltext].all? { |entry| entry[:results].all? { it.keys == %w[id score] && it['score'].is_a?(Float) } })
    assert(relevance[:results].all? { it['relevance'].is_a?(Float) })
    assert_equal({ 'with_relevance' => true }, relevance[:filters])
  end

  def test_a_recall_that_returns_strings_is_logged_like_a_raw_one
    log_on
    found = @htm.recall('sparsevec index limits')

    assert(found.all?(String))
    assert_equal found.size, Log.recent.first[:result_count]
  end

  def test_a_failing_write_does_not_break_recall
    log_on
    warnings = Warnings.new
    HTM.configure { it.logger = warnings }

    found = HTM::Models::RecallLog.stub(:create, ->(**) { raise Sequel::DatabaseError, 'disk full' }) do
      @htm.recall('sparsevec index limits', strategy: :fulltext, raw: true)
    end

    assert_includes found.map { it['id'] }, @first
    assert_equal 0, HTM::Models::RecallLog.count
    assert_equal ['Recall log not written: Sequel::DatabaseError: disk full'], warnings.all
  end

  def test_a_failing_prune_does_not_break_recall
    log_on(prune_every: 1)
    warnings = Warnings.new
    HTM.configure { it.logger = warnings }

    found = Log.stub(:prune!, -> { raise Sequel::DatabaseError, 'locked' }) do
      @htm.recall('sparsevec index limits', strategy: :fulltext, raw: true)
    end

    assert_includes found.map { it['id'] }, @first
    assert_equal 1, HTM::Models::RecallLog.count
    assert_equal ['Recall log not pruned: Sequel::DatabaseError: locked'], warnings.all
  end

  def test_a_failed_write_leaves_the_callers_transaction_usable
    log_on
    warnings = Warnings.new
    HTM.configure { it.logger = warnings }

    HTM.db.transaction do
      # No such robot: the insert fails on the foreign key
      assert_nil Log.record(query: 'q', strategy: :fulltext, filters: {}, robot_id: -1, rows: [{ 'id' => @first }])
      assert_equal 1, HTM.db.get(1)
    end
    assert_equal 0, HTM::Models::RecallLog.count
    assert_match(/\ARecall log not written: Sequel::ForeignKeyConstraintViolation/, warnings.all.first)
  end

  def test_recent_is_newest_first_limited_and_by_robot
    log_on
    other = HTM.new(robot_name: "recall-log-other-#{@marker}")
    @htm.recall('sparsevec')
    other.recall('index')
    @htm.recall('limits')

    assert_equal(%w[limits index sparsevec], Log.recent.map { it[:query] })
    assert_equal(%w[limits index], Log.recent(limit: 2).map { it[:query] })
    assert_equal(%w[limits sparsevec], Log.recent(robot_id: @htm.robot_id).map { it[:query] })
    assert_equal(%w[index], Log.recent(robot_id: other.robot_id).map { it[:query] })
  ensure
    HTM::Models::RecallLog.dataset.delete
    HTM::Models::Robot.where(name: "recall-log-other-#{@marker}").delete
  end

  def test_for_node_lists_the_recalls_that_returned_it_with_its_rank_and_score
    log_on
    rows = @htm.recall('sparsevec index limits', strategy: :hybrid, raw: true)
    top = @htm.recall('sparsevec index limits', strategy: :fulltext, limit: 1, raw: true).first['id']
    other = ([@first, @second] - [top]).first
    position = rows.index { it['id'] == other }

    assert_includes [@first, @second], top
    assert_equal [%w[fulltext hybrid], [1, rows.index { it['id'] == top } + 1]],
                 [Log.for_node(top).map { it[:strategy] }, Log.for_node(top).map { it[:rank] }]
    assert_equal([[position + 1, rows[position]['rrf_score']]], Log.for_node(other).map { it.values_at(:rank, :score) })
    assert_empty Log.for_node(0)
    assert_equal 1, Log.for_node(top, limit: 1).size
  end

  def test_earlier_states_from_history_are_logged_without_a_score
    log_on
    newer = @htm.remember("Sparsevec index limits were raised #{@marker}", supersedes: @first, reason: 'raised')
    @htm.long_term_memory.clear_cache!
    @htm.recall('sparsevec index limits raised', include_history: true)

    entry = Log.recent.first

    assert_equal [newer, @first], entry[:node_ids].first(2)
    assert_equal [%w[id score], %w[id]], entry[:results].first(2).map(&:keys)
    assert_equal({ 'include_history' => true }, entry[:filters])
  end

  def test_prune_rows_keeps_the_newest
    ids = 5.times.map { log_row.id }

    assert_equal 3, Log.prune_rows(2)
    assert_equal ids.last(2), HTM::Models::RecallLog.order(:id).select_map(:id)
    assert_equal 0, Log.prune_rows(2)
    assert_equal 0, Log.prune_rows(10)
  end

  def test_prune_age_deletes_rows_older_than_the_limit
    now = Time.now
    old = log_row(created_at: now - (10 * 86_400)).id
    recent = log_row(created_at: now - 86_400).id

    assert_equal 0, Log.prune_age(30, now)
    assert_equal 1, Log.prune_age(7, now)
    assert_equal [recent], HTM::Models::RecallLog.select_map(:id)
    refute_includes HTM::Models::RecallLog.select_map(:id), old
  end

  def test_prune_applies_both_limits_and_each_can_be_turned_off
    now = Time.now
    log_row(created_at: now - (100 * 86_400))
    3.times { log_row }

    assert_equal 0, Log.prune!(max_rows: 0, max_age_days: 0, now:)
    assert_equal 1, Log.prune!(max_rows: 0, max_age_days: 90, now:)
    assert_equal 1, Log.prune!(max_rows: 2, max_age_days: 0, now:)
    assert_equal 2, HTM::Models::RecallLog.count
  end

  def test_recalls_prune_the_log_when_it_is_their_turn
    log_on(prune_every: 1, max_rows: 2)
    4.times { @htm.recall("sparsevec #{it}") }

    assert_equal(['sparsevec 3', 'sparsevec 2'], Log.recent.map { it[:query] })
  end

  def test_most_recalls_only_insert
    log_on(prune_every: 1_000_000)
    statements = sql_of { @htm.recall('sparsevec index limits') }.grep(/recall_logs/)

    assert_equal 1, statements.size
    assert_match(/\A\(\d+\.\d+s\) INSERT INTO "recall_logs"/, statements.first)
  end

  def test_the_views_are_json_ready
    log_on
    @htm.recall('sparsevec index limits', strategy: :hybrid, timeframe: Time.utc(2020)..(Time.now + 3600))
    views = HTM::NodeView.recall_log_entries(Log.for_node(@first))

    assert_equal %i[id query strategy filters robot_id robot results node_ids result_count created_at rank score], views.first.keys
    assert_equal Log.recent.first[:created_at].iso8601, views.first[:created_at]
    assert_equal JSON.parse(JSON.generate(views)), JSON.parse(JSON.generate(JSON.parse(JSON.generate(views))))
    assert_match(/\A2020-01-01T00:00:00Z\.\./, views.first[:filters]['timeframe'])
  end

  def test_an_empty_log_lists_nothing_and_a_limit_is_kept_in_bounds
    assert_empty Log.recent
    assert_empty Log.for_node(@first)

    3.times { log_row(node_ids: Sequel.pg_array([@first], :bigint), results: Sequel.pg_jsonb([{ 'id' => @first }])) }

    assert_equal 1, Log.recent(limit: 0).size
    assert_equal 3, Log.recent(limit: 5_000).size
    assert_equal 1, Log.for_node(@first.to_s, limit: -1).size
  end

  def test_the_table_is_one_of_htms
    assert_includes HTM::Database::TABLES, 'recall_logs'
  end

  private

  def log_on(**settings)
    HTM.configure do |config|
      config.recall_log.enabled = true
      settings.each { |name, value| config.recall_log.public_send(:"#{name}=", value) }
    end
  end

  def log_row(**) = HTM::Models::RecallLog.create(query: 'q', strategy: 'fulltext', **)

  # The SQL statements the block runs
  def sql_of
    statements = Statements.new
    HTM.db.loggers << statements
    yield
    statements.all
  ensure
    HTM.db.loggers.delete(statements)
  end
end
