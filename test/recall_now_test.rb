# frozen_string_literal: true

require_relative 'test_helper'
require 'htm/node_view'

# recall(now:): the moment relative phrases, the default upper bound and
# recency are measured from
class RecallNowTest < Minitest::Test
  Extractor = HTM::TimeframeExtractor
  # A Wednesday
  NOW = Time.utc(2026, 2, 18, 15, 30)

  # The phrases, as asked at NOW with weeks starting on Sunday, in NOW's zone
  PHRASES = {
    'yesterday'            => [[2026, 2, 17], [2026, 2, 17, 23, 59, 59]],
    'today'                => [[2026, 2, 18], [2026, 2, 18, 15, 30]],
    'this week'            => [[2026, 2, 15], [2026, 2, 18, 15, 30]],
    'last week'            => [[2026, 2, 8], [2026, 2, 14, 23, 59, 59]],
    'last month'           => [[2026, 1, 1], [2026, 1, 31, 23, 59, 59]],
    'since monday'         => [[2026, 2, 16], [2026, 2, 18, 15, 30]],
    'recently'             => [[2026, 2, 15, 15, 30], [2026, 2, 18, 15, 30]],
    'in the last 2 days'   => [[2026, 2, 16, 15, 30], [2026, 2, 18, 15, 30]],
    '3 days ago'           => [[2026, 2, 15], [2026, 2, 15, 23, 59, 59]],
    'an hour ago'          => [[2026, 2, 18, 14], [2026, 2, 18, 14, 59, 59]],
    'this weekend'         => [[2026, 2, 14], [2026, 2, 15, 23, 59, 59]],
    'last weekend'         => [[2026, 2, 14], [2026, 2, 15, 23, 59, 59]],
    'weekend before last'  => [[2026, 2, 7], [2026, 2, 8, 23, 59, 59]],
    'two weekends ago'     => [[2026, 2, 7], [2026, 2, 8, 23, 59, 59]]
  }.freeze

  # RelevanceScorer alone, with a fixed half-life and no database
  class Scorer
    include HTM::LongTermMemory::RelevanceScorer

    public :recency_score

    def recency_half_life_hours = 1.0
  end

  # ---- the extractor ----

  def test_every_phrase_is_measured_from_now
    PHRASES.each do |phrase, (first, last)|
      range = Extractor.extract("deploys #{phrase}", now: NOW).timeframe

      assert_equal Time.utc(*first)..Time.utc(*last), range, phrase
      assert_predicate range.begin, :utc?, phrase
    end
  end

  def test_phrases_are_read_in_the_zone_of_now
    tokyo = Time.new(2026, 2, 18, 1, 0, 0, '+09:00') # still the 17th in UTC
    %w[yesterday today].zip([17, 18]).each do |phrase, day|
      assert_equal Time.new(2026, 2, day, 0, 0, 0, '+09:00'), Extractor.extract(phrase, now: tokyo).timeframe.begin, phrase
    end
  end

  def test_without_now_the_wall_clock_decides
    Time.stub(:now, Time.new(2026, 12, 5, 10)) do
      assert_equal Extractor.extract('last month', now: Time.now).timeframe, Extractor.extract('last month').timeframe
      assert_equal Time.new(2026, 11, 1), HTM::Timeframe.normalize('last month').begin
    end
  end

  def test_normalize_measures_strings_arrays_and_auto_from_now
    yesterday = Time.utc(2026, 2, 17)..Time.utc(2026, 2, 17, 23, 59, 59)

    assert_equal yesterday, HTM::Timeframe.normalize('yesterday', now: NOW)
    assert_equal [yesterday], HTM::Timeframe.normalize(['yesterday'], now: NOW)
    assert_equal yesterday, HTM::Timeframe.normalize(:auto, query: 'deploys yesterday', now: NOW).timeframe
    assert_equal Time.new(2026, 3, 1), HTM::Timeframe.normalize('2026-03-01', now: NOW).begin
  end

  # ---- zones ----

  def test_zone_tells_local_times_from_the_others
    zone = Extractor::Zone

    assert zone.local?(Time.now)
    refute zone.local?(NOW)
    refute zone.local?(Time.new(2026, 2, 18, 0, 0, 0, '+09:00'))
    assert_equal(['UTC', 32_400], [NOW, Time.new(2026, 2, 18, 0, 0, 0, '+09:00')].map { zone.zone_of(it) })
    assert_equal NOW, zone.restore(NOW, zone.wall_clock(NOW))
  end

  # ---- the query ----

  def test_now_is_validated_like_as_of
    assert_raises(HTM::ValidationError) { query(now: 42) }
    assert_raises(HTM::ValidationError) { query(now: 'no such time') }
    assert_nil query.now
    assert_equal NOW, query(now: NOW).now
    assert_equal Time.parse('2026-02-14T10:00:00Z'), query(now: '2026-02-14T10:00:00Z').now
  end

  def test_a_recall_without_a_timeframe_is_bounded_by_now
    assert_equal NOW, filters(now: NOW).not_after
    assert_equal NOW, filters(now: NOW, timeframe: :auto).not_after
    assert_equal NOW, filters(now: NOW, timeframe: ' ').not_after
  end

  def test_an_explicit_timeframe_is_not_bounded_by_now
    explicit = filters(now: NOW, timeframe: Time.utc(2026, 3, 1)..Time.utc(2026, 3, 2))

    assert_nil explicit.not_after
    assert_nil filters(now: NOW, timeframe: 'last week').not_after
    assert_equal NOW, explicit.now
  end

  def test_without_now_nothing_is_bounded
    assert_nil filters.now
    assert_nil filters.not_after
  end

  def test_now_and_as_of_are_independent
    asked = filters(now: NOW)
    valid = filters(as_of: NOW)

    assert_nil asked.as_of
    assert_equal [NOW, nil, nil], [valid.as_of, valid.now, valid.not_after]
  end

  def test_recall_options_pass_what_narrows_a_recall
    given = HTM::NodeView.recall_options(limit: 5, strategy: 'hybrid', tags: %w[a:b], tag_match: 'all', sources: %w[fulltext],
                                         observe: false, offset: 10, distinct: 'document_id')

    assert_equal [%w[a:b], 'all', %w[fulltext], false, 10, 'document_id'],
                 given.values_at(:tags, :tag_match, :sources, :observe, :offset, :distinct)
    assert_equal [[], :any, nil, true, 0, nil],
                 HTM::NodeView.recall_options(limit: 5, strategy: 'hybrid').values_at(:tags, :tag_match, :sources, :observe, :offset, :distinct)
  end

  def test_recall_options_pass_now
    assert_equal '2026-02-14', HTM::NodeView.recall_options(limit: 5, strategy: 'hybrid', now: '2026-02-14')[:now]
    assert_nil HTM::NodeView.recall_options(limit: 5, strategy: 'hybrid')[:now]
  end

  # ---- the filters ----

  def test_the_cache_key_tells_moments_apart
    key = filters(now: NOW).cache_key

    refute_equal filters.cache_key, key
    refute_equal filters(now: NOW + 0.25).cache_key, key
    refute_equal filters(now: NOW, timeframe: NOW..NOW).cache_key, key
  end

  def test_the_cache_key_is_the_same_for_the_same_question
    assert_equal filters.cache_key, filters.cache_key
    assert_equal filters(now: NOW).cache_key, filters(now: NOW.dup).cache_key
  end

  def test_not_after_reads_the_time_axis
    skip_without_database

    assert_equal "(n.occurred_at <= '2026-02-18T15:30:00.000000Z')", filters(now: NOW).conditions(table_alias: 'n').first
    assert_equal "(created_at <= '2026-02-18T15:30:00.000000Z')", filters(now: NOW, time_axis: :recorded).conditions.first
  end

  # ---- recency ----

  def test_age_is_measured_from_now
    scorer = Scorer.new

    assert_in_delta Math.exp(-2.0), scorer.recency_score(NOW - 7200, NOW), 0.0001
    assert_in_delta 1.0, scorer.recency_score(NOW + 7200, NOW), 0.0001
    assert_in_delta Math.exp(-2.0), scorer.recency_score(Time.now - 7200), 0.001
  end

  private

  def query(**) = HTM::RecallQuery.build('topic', **)

  def filters(**) = query(**).search_kwargs[:filters]
end
