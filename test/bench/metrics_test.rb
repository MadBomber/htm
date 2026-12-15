# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'

# The benchmark's arithmetic
class BenchMetricsTest < Minitest::Test
  M = HTM::Bench::Metrics

  def test_recall_at_is_the_share_of_evidence_in_the_first_k
    assert_in_delta 0.5, M.recall_at(%w[a x b], %w[a b], 2)
    assert_in_delta 1.0, M.recall_at(%w[a x b], %w[a b], 3)
    assert_nil M.recall_at(%w[a], [], 3)
  end

  def test_reciprocal_rank_is_one_over_the_first_evidence_position
    assert_in_delta 1.0 / 3, M.reciprocal_rank([nil, 'x', 'b'], %w[a b])
    assert_in_delta 0.0, M.reciprocal_rank(%w[x], %w[a])
    assert_nil M.reciprocal_rank(%w[a], [])
  end

  def test_percentile_is_nearest_rank
    values = (1..20).to_a

    assert_equal 10, M.percentile(values, 50)
    assert_equal 19, M.percentile(values, 95)
    assert_nil M.percentile([], 50)
  end

  def test_retrieval_leaves_questions_without_evidence_out
    rows = [{ ranked: %w[a], evidence: %w[a], found_by: %w[fulltext vector] },
            { ranked: %w[x b], evidence: %w[b], found_by: %w[vector] },
            { ranked: %w[a], evidence: [] }]
    retrieval = M.retrieval(rows, cutoffs: [1, 2])

    assert_equal 2, retrieval['scored']
    assert_in_delta 0.5, retrieval['recall@1']
    assert_in_delta 1.0, retrieval['recall@2']
    assert_in_delta 0.75, retrieval['mrr']
    assert_equal({ 'fulltext' => 0.5, 'vector' => 1.0 }, retrieval['found_by'])
  end

  def test_splits_report_the_tuning_subset_and_the_rest_apart
    rows = [{ subset: 'tune', kind: 'single_fact', ranked: %w[a], evidence: %w[a], latency_ms: 1.0, tokens: 3 },
            { subset: 'held_out', kind: 'single_fact', ranked: %w[x], evidence: %w[a], latency_ms: 2.0, tokens: 5 }]
    splits = M.splits(rows, tuning_subset: 'tune', cutoffs: [1])

    assert_in_delta 0.5, splits.dig('all', 'retrieval', 'recall@1')
    assert_in_delta 1.0, splits.dig('tuning', 'retrieval', 'recall@1')
    assert_in_delta 0.0, splits.dig('held_out', 'retrieval', 'recall@1')
    assert_nil splits.dig('all', 'answers')
    assert_equal ['all'], M.splits(rows, tuning_subset: nil).keys
  end

  def test_accuracy_counts_only_judged_rows
    accuracy = M.accuracy([{ correct: true }, { correct: false }, { correct: nil }])

    assert_equal({ 'judged' => 2, 'correct' => 1, 'accuracy' => 0.5 }, accuracy)
    assert_nil M.accuracy([{ correct: nil }])
  end
end
