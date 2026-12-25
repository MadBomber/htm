# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'
require 'fileutils'
require 'stringio'

# Results: run ids, the store, the log, the report and the thresholds
class BenchResultTest < Minitest::Test
  B = HTM::Bench

  def setup
    @directory = File.expand_path("../../tmp/bench-result-test-#{Process.pid}", __dir__)
  end

  def teardown
    FileUtils.rm_rf(@directory)
  end

  def test_the_run_id_is_the_time_and_a_clean_label
    time = Time.utc(2026, 12, 15, 10, 15)

    assert_equal '20261215-101500-no-vector', B::Result.run_id(time, 'no vector!')
    assert_equal '20261215-101500', B::Result.run_id(time, '!!')
  end

  def test_the_store_finds_runs_by_name
    store = B::Store.new(@directory)
    %w[20260101-000000 20260102-000000-a].each { store.write(result(it)) }

    assert_equal '20260102-000000-a', store.load('latest')['run_id']
    assert_equal '20260101-000000', store.load('previous')['run_id']
    assert_equal '20260102-000000-a', store.load('20260102')['run_id']
    assert_equal '20260102-000000-a', store.load('a')['run_id']
    assert_raises(ArgumentError) { store.load('2026') }
  end

  def test_the_log_is_one_json_object_per_line
    io = StringIO.new
    B::RunLog.new(io, clock: -> { Time.utc(2026, 1, 1) }).call(event: 'start', corpus: 'x')

    assert_equal({ 'at' => '2026-01-01T00:00:00.000Z', 'event' => 'start', 'corpus' => 'x' }, JSON.parse(io.string))
  end

  def test_the_report_shows_each_split_and_kind
    report = B::Report.run(result('r1'))

    assert_includes report, 'Run r1'
    assert_match(/^all\s+2\s+2\s+0\.5\s+1\s+0\.75/, report)
    assert_match(/^single_fact\s+2\s+2\s+0\.5/, report)
    assert_match(/^c2\s+2\s+2\s+0\.5/, report)
    assert_includes report, 'Caveat: lexical'
  end

  def test_a_comparison_warns_when_more_than_one_setting_differs
    other = result('r2', recall: 0.75)
    other['settings'] = other['settings'].merge('limit' => 5, 'timeframe' => 'bound')
    report = B::Report.compare(result('r1'), other)

    assert_includes report, '2 settings differ'
    assert_match(/^all\s+recall@1\s+0\.5\s+0\.75\s+\+0\.25/, report)
    assert_includes B::Report.compare(result('r1'), result('r2')), 'No setting differs.'
  end

  def test_the_report_shows_how_the_tags_are_spread
    run = result('r1', ingest: { 'nodes' => 4, 'tags' => 3, 'node_tags' => 6, 'most_common_tag_nodes' => 1 })
    other = result('r2', ingest: { 'nodes' => 4, 'tags' => 5, 'node_tags' => 6, 'most_common_tag_nodes' => 3 })

    assert_includes B::Report.run(run), 'Tag spread: 3 distinct tags, 1.5 links per node, the most common tag on 25.0% of nodes'
    comparison = B::Report.compare(run, other)

    assert_match(/^ingest\s+distinct tags\s+3\s+5\s+\+2$/, comparison)
    assert_match(/^ingest\s+most common tag share\s+0\.25\s+0\.75\s+\+0\.5$/, comparison)
  end

  def test_the_report_shows_what_enrichment_cost
    run = result('r1', ingest: { 'turns' => 2, 'tag_calls' => 8, 'tag_seconds' => 4.0 })
    other = result('r2', ingest: { 'turns' => 2, 'tag_calls' => 4, 'tag_seconds' => 3.0 })

    assert_match(/^type\s+calls\s+per turn\s+s per call\s+seconds\ntag\s+8\s+4\s+0\.5\s+4$/, B::Report.run(run))
    assert_match(/^ingest\s+tag calls: per turn\s+4\s+2\s+-2$/, B::Report.compare(run, other))
    refute_includes B::Report.run(result('r3')), 'Enrichment calls'
  end

  def test_a_result_without_tag_counts_shows_no_tag_spread
    refute_includes B::Report.run(result('r1')), 'Tag spread'
    refute_includes B::Report.compare(result('r1'), result('r2')), 'distinct tags'
    assert_empty B::TagSpread.figures({ 'nodes' => 0, 'tags' => 0, 'node_tags' => 0, 'most_common_tag_nodes' => 0 })
  end

  def test_thresholds_are_the_measured_values_less_the_margin
    thresholds = B::Thresholds.record(result('r1'), margin: 0.02)

    assert_in_delta 0.48, thresholds.dig('minimums', 'all', 'recall@1')
    assert_empty B::Thresholds.failures(result('r2'), thresholds)
  end

  def test_a_run_below_a_threshold_fails
    thresholds = B::Thresholds.record(result('r1'))
    failures = B::Thresholds.failures(result('r2', recall: 0.25), thresholds)

    assert_includes failures, 'all recall@1: 0.25, below the threshold 0.48'
    assert_includes failures, 'single_fact recall@1: 0.25, below the threshold 0.48'
    assert_includes failures, 'c1 recall@1: 0.25, below the threshold 0.48'
  end

  def test_a_run_of_some_subsets_is_checked_on_those_alone
    thresholds = B::Thresholds.record(result('r1'))
    partial = result('r2', recall: 0.25, subsets: %w[c2])
    partial['metrics']['by_subset']['c2'] = result('r1').dig('metrics', 'by_subset', 'c2')

    assert_empty B::Thresholds.failures(partial, thresholds)
    assert_equal ['c3: no thresholds were recorded for it'], B::Thresholds.failures(result('r3', subsets: %w[c3]), thresholds)
  end

  def test_a_run_on_other_settings_or_another_corpus_cannot_be_checked
    thresholds = B::Thresholds.record(result('r1'))
    other = result('r2')
    other['settings'] = other['settings'].merge('limit' => 5)
    other['corpus'] = other['corpus'].merge('sha256' => 'other')

    assert_equal ['the corpus differs from the one the thresholds were recorded on',
                  'settings differ from those the thresholds were recorded with: limit'],
                 B::Thresholds.failures(other, thresholds)
  end

  private

  def result(run_id, recall: 0.5, subsets: %w[c1 c2], ingest: {})
    retrieval = { 'scored' => 2, 'recall@1' => recall, 'recall@3' => 1.0, 'mrr' => 0.75, 'found_by' => { 'vector' => 1.0 } }
    summary = { 'questions' => 2, 'retrieval' => retrieval.merge('by_kind' => { 'single_fact' => retrieval }),
                'answers' => nil, 'latency_ms' => { 'p50' => 1.0, 'p95' => 2.0 }, 'tokens' => { 'mean' => 10.0 } }
    { 'run_id' => run_id, 'htm_version' => '0.0.0', 'git' => { 'commit' => 'abc', 'dirty' => false },
      'corpus' => { 'name' => 'tiny', 'version' => '1', 'sha256' => 'f', 'sessions' => 1, 'turns' => 2, 'questions' => 2,
                    'kinds' => { 'single_fact' => 2 } },
      'settings' => { 'limit' => 10, 'timeframe' => 'window', 'cutoffs' => [1, 3] }, 'models' => { 'embedding' => 'lexical' },
      'tiers' => [1], 'deterministic' => true, 'caveat' => 'lexical', 'ingest' => { 'nodes' => 2, 'seconds' => 0.1, **ingest },
      'metrics' => { 'all' => summary, 'by_subset' => subsets.to_h { [it, summary] } } }
  end
end
