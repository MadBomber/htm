# frozen_string_literal: true

require "test_helper"

# Paths that run on every recall must not send a statement for each row, or
# read columns and rows they do not use
class HotPathQueriesTest < Minitest::Test
  # A Sequel logger that keeps the SQL
  class SqlLog
    attr_reader :statements

    def initialize = @statements = []
    def info(message) = @statements << message
    def debug(_) = nil
    alias warn debug
    alias error debug
  end

  def setup
    skip_without_database
    configure_htm_with_mocks
    @marker = "hotpath#{SecureRandom.hex(4)}"
    @htm    = HTM.new(robot_name: "hot-#{@marker}")
    @ids    = Array.new(6) { @htm.remember("#{@marker} fact number #{it}") }
    @links  = HTM.db[:robot_nodes].where(robot_id: @htm.robot_id)
    @links.update(working_memory: false)
  end

  def teardown
    return unless @marker

    HTM.db[:nodes].where(id: @ids).delete
    HTM.db[:robots].where(Sequel.like(:name, "%#{@marker}%")).delete
  end

  def test_recall_sends_as_many_statements_for_six_rows_as_for_one
    one = log { @htm.recall(@marker, strategy: :fulltext, limit: 1) }
    six = log { @htm.recall(@marker, strategy: :fulltext, limit: 6) }

    assert_equal one.size, six.size
    assert_equal 6, @links.where(working_memory: true).count
  end

  def test_recall_does_not_link_the_robot_to_a_node_of_another
    other = HTM.new(robot_name: "hot-other-#{@marker}")

    assert_equal 6, other.recall(@marker, strategy: :fulltext, limit: 6).size
    assert_equal 0, HTM.db[:robot_nodes].where(robot_id: other.robot_id).count
  end

  def test_nodes_evicted_while_recalling_are_not_marked
    small = HTM.new(robot_name: @htm.robot_name, working_memory_size: tokens_of(2))
    small.recall(@marker, strategy: :fulltext, limit: 6)

    assert_equal small.working_memory.held(@ids).sort, @links.where(working_memory: true).select_order_map(:node_id)
    assert_operator small.working_memory.node_count, :<, 6
  end

  def test_mark_recalled_leaves_marked_links_alone
    @htm.long_term_memory.mark_recalled(robot_id: @htm.robot_id, node_ids: @ids)
    before = @links.select_order_map(:updated_at)
    @htm.long_term_memory.mark_recalled(robot_id: @htm.robot_id, node_ids: @ids)

    assert_equal before, @links.select_order_map(:updated_at)
  end

  def test_labels_do_not_read_embeddings_or_content
    nodes_query = log { HTM::Epistemics.labels(@ids) }.find { it.include?('FROM "nodes"') }

    refute_includes nodes_query, "SELECT *"
    refute_includes nodes_query, "embedding"
  end

  def test_fulltext_adds_trigram_matches_only_below_the_limit
    typo  = @htm.remember("#{@marker}x misspelled")
    @ids << typo
    found = ->(limit) { @htm.long_term_memory.search_fulltext(query: @marker, limit:).map { [it["id"], it["match_type"]] } }

    assert_equal ["tsvector"], found.call(6).map(&:last).uniq
    assert_includes found.call(7), [typo, "trigram"]
  end

  def test_group_sync_uses_one_statement_and_restores_deleted_links
    robots = %w[a b].map { @htm.long_term_memory.register_robot("#{it}-#{@marker}") }
    ledger = HTM::RobotGroup::WorkingMemoryLedger
    ledger.flag([robots.first], @ids)
    HTM.db[:robot_nodes].where(robot_id: robots.first, node_id: @ids.first).update(deleted_at: Time.now)

    assert_equal 1, log { assert_equal 7, ledger.flag(robots, @ids) }.size
    assert_equal([6, 6], robots.map { ledger.node_ids_for(it).size })
    assert_equal 0, ledger.flag(robots, @ids)
    assert_equal 0, ledger.flag([], @ids)
  end

  private

  def tokens_of(count) = HTM.db[:nodes].where(id: @ids.first(count)).sum(:token_count)

  def log
    recorder = SqlLog.new
    HTM.db.loggers << recorder
    yield
    recorder.statements
  ensure
    HTM.db.loggers.delete(recorder)
  end
end
