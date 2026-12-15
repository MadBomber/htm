# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'
require 'json'

# Runs of different conversations pooled into one result from their logs
class BenchPoolTest < Minitest::Test
  B = HTM::Bench

  def test_runs_pool_to_the_numbers_of_one_run_over_both
    rows = { 'c1' => [row('c1/q1', 'c1', %w[t1], %w[t1 t2]), row('c1/q2', 'c1', [], %w[t1])],
             'c2' => [row('c2/q1', 'c2', %w[t9], %w[t3 t9])] }
    pooled = B::Pool.result([result('r1', 'c1', rows['c1']), result('r2', 'c2', rows['c2'])],
                            [log(rows['c1']), log(rows['c2'])], run_id: 'pooled')

    assert_equal %w[r1 r2], pooled['pooled_from']
    assert_equal B::Metrics.splits(rows.values.flatten, cutoffs: [1, 10]), pooled['metrics']
    assert_equal %w[c1 c2], pooled.dig('corpus', 'subsets')
    assert_equal 3, pooled.dig('corpus', 'questions')
    assert_equal({ 'nodes' => 10, 'seconds' => 3.0 }, pooled['ingest'])
    assert_includes B::Report.run(pooled), 'c2'
  end

  def test_runs_that_differ_or_overlap_are_not_pooled
    rows = [row('c1/q1', 'c1', %w[t1], %w[t1])]
    other = result('r2', 'c1', rows).merge('settings' => { 'limit' => 5, 'cutoffs' => [1, 10] })
    error = assert_raises(ArgumentError) { B::Pool.result([result('r1', 'c1', rows), other], [log(rows), log(rows)], run_id: 'x') }

    assert_includes error.message, 'differ in settings'
    assert_includes error.message, 'c1 is in more than one run'
  end

  def test_a_log_without_all_its_questions_is_refused
    rows = [row('c1/q1', 'c1', %w[t1], %w[t1]), row('c1/q2', 'c1', %w[t2], %w[t2])]
    error = assert_raises(ArgumentError) do
      B::Pool.result([result('r1', 'c1', rows), result('r2', 'c2', [])], [log(rows.first(1)), log([])], run_id: 'x')
    end

    assert_includes error.message, "r1's log holds 1 of its 2 questions"
  end

  private

  def row(id, subset, evidence, ranked)
    { id:, kind: evidence.empty? ? 'abstention' : 'single_fact', subset:, evidence:, ranked:, found_by: %w[vector],
      tokens: 10, returned: ranked.size, latency_ms: 5.0 }
  end

  def result(run_id, subset, rows)
    { 'run_id' => run_id, 'htm_version' => '1', 'git' => {}, 'adapter' => 'locomo', 'started_at' => '2026-12-15T10:00:00Z',
      'finished_at' => '2026-12-15T11:00:00Z', 'judge_prompt_sha256' => nil,
      'corpus' => { 'name' => subset, 'version' => 'locomo10', 'description' => 'LoCoMo', 'sha256' => 'abc', 'sessions' => 1,
                    'turns' => 2, 'questions' => rows.size, 'left_out' => 0, 'subsets' => [subset], 'kinds' => { 'single_fact' => 1 } },
      'settings' => { 'limit' => 10, 'cutoffs' => [1, 10] }, 'models' => { 'embedding' => 'e' }, 'tiers' => [1],
      'deterministic' => true, 'caveat' => nil, 'ingest' => { 'nodes' => 5, 'seconds' => 1.5 }, 'questions' => {},
      'metrics' => { 'all' => { 'questions' => rows.size } } }
  end

  def log(rows)
    [{ 'at' => 'x', 'event' => 'start' }, *rows.map { { 'at' => 'x', 'event' => 'question', **it.transform_keys(&:to_s) } }]
      .map { "#{JSON.generate(it)}\n" }.join
  end
end
