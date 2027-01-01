# frozen_string_literal: true

require_relative 'narrowing_test_support'

# HTM::MetadataMatch: conditions on different metadata keys joined by "or" (#207)
class MetadataMatchTest < Minitest::Test
  include NarrowingTestSupport

  Match = HTM::MetadataMatch

  # Everything but what has neither: dementia and insulin are reviews, only dementia is of the Cell Rep
  CELL_OR_TRIAL = { journal: ['Cell Rep', Match.of(kind: 'trial')] }.freeze

  def test_either_key_will_do
    assert_equal %i[dementia diabetes], matched(metadata: CELL_OR_TRIAL)
    assert_equal %i[dementia diabetes], recalled(nil, metadata: CELL_OR_TRIAL).sort
    assert_equal %i[dementia diabetes], recalled('amyloid', metadata: CELL_OR_TRIAL).sort
  end

  def test_it_may_be_the_only_value
    assert_equal %i[diabetes], matched(metadata: { journal: Match.of(kind: 'trial') })
  end

  def test_what_is_asked_of_other_keys_must_match_as_well
    assert_equal %i[dementia], matched(metadata: { **CELL_OR_TRIAL, year: 2024 })
  end

  def test_all_its_own_keys_must_match_and_each_may_have_several_values
    assert_equal %i[diseases], matched(metadata: { year: Match.of(kind: 'review', open: true) })
    assert_equal %i[dementia diabetes diseases insulin], matched(metadata: { year: [1900, Match.of(kind: %w[review trial])] })
  end

  def test_it_finds_a_value_in_a_stored_list
    assert_equal %i[dementia diseases], matched(metadata: { journal: ['Blood', Match.of(authors: 'Okafor')] })
  end

  def test_it_may_hold_another
    assert_equal %i[diabetes diseases], matched(metadata: { journal: Match.of(year: [2025, Match.of(open: true)]) })
  end

  def test_every_strategy_takes_it
    embed_queries
    %i[vector hybrid].each do |strategy|
      assert_equal %i[dementia diabetes], recalled('amyloid', strategy:, sources: (%i[vector fulltext] if strategy == :hybrid), metadata: CELL_OR_TRIAL).sort
    end
  end

  def test_a_facet_counted_without_its_filter_leaves_it_out_too
    by = { metadata: %w[journal kind] }
    counted = @htm.facets(by:, except: :metadata, metadata: { **CELL_OR_TRIAL, kind: 'review' })[:metadata]

    assert_equal({ 'Cell Rep' => 1, 'Blood' => 1 }, counted['journal'])
    assert_equal({ 'review' => 1, 'trial' => 1 }, counted['kind'])
  end

  def test_the_cache_tells_two_apart_and_knows_an_equal_one_again
    other = { journal: ['Cell Rep', Match.of(kind: 'review')] }

    assert_equal [2, 3], [@htm.count(metadata: CELL_OR_TRIAL), @htm.count(metadata: other)]
    hits = -> { @htm.long_term_memory.stats[:cache][:hits] }
    before = hits.call
    @htm.count(metadata: { journal: ['Cell Rep', Match.of(kind: 'trial')] })

    assert_equal before + 1, hits.call
  end

  def test_one_that_asks_nothing_or_what_no_filter_can_is_refused
    [{}, { kind: [] }, 'trial', nil, { 3 => 'x' }, { kind: Match.of({}) }].each do |wanted|
      assert_raises(HTM::ValidationError, wanted.inspect) { @htm.count(metadata: { journal: ['Cell Rep', Match.of(wanted)] }) }
    end
  end

  def test_a_value_is_not_read_as_sql
    assert_empty matched(metadata: { journal: Match.of("kind' OR TRUE --" => "x' OR TRUE --") })
  end

  def test_the_recall_log_can_keep_it
    assert_equal({ 'journal' => ['Cell Rep', 'metadata {"kind":"trial"}'] }, HTM::RecallLog.jsonable(CELL_OR_TRIAL))
  end
end
