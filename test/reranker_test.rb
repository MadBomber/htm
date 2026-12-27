# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# The bounds of the rerank stage, without a database
# (HTM::LongTermMemory::Reranker::Adjustment and Diversity)
class RerankerBoundsTest < Minitest::Test
  Reranker = HTM::LongTermMemory::Reranker
  NOW = Time.utc(2026, 1, 1)

  # The rows that push every signal as high, and as low, as it goes
  BEST  = { 'occurred_at' => NOW, 'restated_count' => 1_000_000, 'confidence' => 1.0 }.freeze
  WORST = { 'occurred_at' => Time.utc(1900, 1, 1), 'restated_count' => 1, 'confidence' => 0.0 }.freeze

  def adjustment(max: 0.1, weights: [0.5, 0.25, 0.25])
    recency_weight, restated_weight, confidence_weight = weights
    Reranker::Adjustment.new(max_adjustment: max, recency_weight:, restated_weight:, confidence_weight:, decay_hours: 168.0)
  end

  # The strongest opposing adjustments: everything for one row, everything against the other

  def test_the_strongest_opposing_adjustments_are_exactly_the_one_bound_apart
    [[0.1, [0.5, 0.25, 0.25]], [0.1, [1, 0, 0]], [0.1, [9, 9, 9]], [0.5, [0.1, 0.7, 0.2]]].each do |max, weights|
      bounded = adjustment(max:, weights:)

      assert_in_delta 1.0 + max, bounded.factor(BEST, NOW) / bounded.factor(WORST, NOW), 1e-9
    end
  end

  def test_a_relevance_beyond_the_bound_is_never_overtaken_at_either_end_of_the_range
    high, low = [WORST, BEST].map { adjustment.factor(it, NOW) }

    [1.0, 0.5, 1e-9].each do |lead|
      behind = lead / 1.1

      assert_operator lead * high, :>, behind * 0.999999 * low, "#{lead} was overtaken by a relevance below the bound"
      assert_operator lead * high, :<, behind * 1.000001 * low, "a near-tie at #{lead} was not broken"
    end
  end

  def test_a_relevance_of_zero_never_overtakes
    assert_operator 1e-12 * adjustment.factor(WORST, NOW), :>, 0.0 * adjustment.factor(BEST, NOW)
  end

  def test_every_factor_stays_within_the_bound
    random = Random.new(138)
    rows = Array.new(200) do
      { 'occurred_at' => NOW - random.rand(-1e6..1e9), 'restated_count' => random.rand(0..100), 'confidence' => random.rand }
    end
    factors = rows.map { adjustment.factor(it, NOW) }

    assert_operator factors.max / factors.min, :<=, 1.1 + 1e-9
  end

  def test_no_adjustment_and_no_weights_leave_every_factor_at_one
    assert_in_delta 1.0, adjustment(max: 0.0).factor(WORST, NOW)
    assert_in_delta 1.0, adjustment(weights: [0, 0, 0]).factor(WORST, NOW)
  end

  # Each signal

  def test_each_signal_runs_from_minus_one_to_one
    bounded = adjustment

    assert_equal [1.0, 1.0, -1.0], [bounded.recency(NOW, NOW), bounded.recency(NOW + 60, NOW), bounded.recency(nil, NOW)]
    assert_in_delta((2 * Math.exp(-1)) - 1, bounded.recency((NOW - (168 * 3600)).iso8601, NOW))
    assert_equal([-1.0, -1.0, 1.0], [nil, 1, 32].map { bounded.restatement(it) })
    assert_equal([1.0, 0.0, -1.0], [1.0, 0.5, 0.0].map { bounded.certainty(it) })
  end

  # Diversity

  def rows(*scores) = scores.each.with_index(1).map { |score, id| { 'id' => id, 'rerank_score' => score } }

  def choose(rows, count: rows.size, strength: 0.5, similarities: {})
    Reranker::Diversity.new(strength:, similarities:).choose(rows, count).map { it['id'] }
  end

  def test_a_near_copy_makes_way_for_something_else
    assert_equal [1, 3, 2], choose(rows(1.0, 0.95, 0.6), similarities: { [1, 2] => 1.0 })
  end

  def test_diversity_overtakes_only_within_its_own_bound
    copies = { [1, 2] => 1.0, [1, 3] => 0.0 }

    assert_equal [1, 2, 3], choose(rows(1.0, 0.9, 0.44), similarities: copies)
    assert_equal [1, 3, 2], choose(rows(1.0, 0.9, 0.46), similarities: copies)
  end

  def test_adjustment_and_diversity_together_overtake_only_within_the_product_of_their_bounds
    against, for_it = [WORST, BEST].map { adjustment.factor(it, NOW) }
    bound = 1.1 / (1 - 0.5)

    [[0.999, [1, 2, 3]], [1.001, [1, 3, 2]]].each do |share, order|
      candidates = rows(10.0, 1.0 * against, share / bound * for_it)

      assert_equal order, choose(candidates, similarities: { [1, 2] => 1.0 })
    end
  end

  def test_no_strength_or_no_comparable_embedding_changes_nothing
    assert_equal [1, 2, 3], choose(rows(1.0, 0.9, 0.8), strength: 0.0, similarities: { [1, 2] => 1.0 })
    assert_equal [1, 2, 3], choose(rows(1.0, 0.9, 0.8), similarities: { [1, 9] => 1.0 })
    assert_equal [1, 2], choose(rows(1.0, 0.9, 0.8), count: 2)
  end

  # What a scorer reads and returns

  def test_a_scorer_reads_the_date_and_the_content
    assert_equal '2025-03-04: moved to Lisbon',
                 Reranker.scored_text('occurred_at' => Time.utc(2025, 3, 4, 12), 'content' => 'moved to Lisbon')
    assert_equal 'no date', Reranker.scored_text('content' => 'no date')
  end

  def test_scores_must_be_one_number_from_zero_to_one_for_each_text
    assert_equal [0.0, 1.0], Reranker.checked_scores([0, 1], 2)
    [nil, [0.5], [0.5, 1.5], [0.5, -0.1], [0.5, Float::NAN], [0.5, 'x']].each do |scores|
      assert_raises(ArgumentError) { Reranker.checked_scores(scores, 2) }
    end
  end
end

# The rerank stage of recall(strategy: :hybrid)
class RerankTest < Minitest::Test
  include EntityTestSupport
  include ExactNeighbors

  FUSED = HTM::LongTermMemory::Reranker::FusedOrder

  # Embeds every query as the first axis
  module FirstAxis
    def self.embed(_text) = [1.0, 0.0]
  end

  def self.vector(similarity) = [similarity, Math.sqrt(1.0 - (similarity**2))]

  def setup
    super
    @ltm = HTM::LongTermMemory.new(HTM::Database.default_config, cache_size: 0)
    @now = Time.now
  end

  def test_rerank_false_and_rerank_off_keep_the_fused_order
    old  = memory('older', similarity: 0.9, occurred_at: @now - (90 * 86_400))
    new  = memory('newer', similarity: 0.89, occurred_at: @now)
    fused = [old.id, new.id]

    assert_equal fused, ids
    assert_equal fused.reverse, ids(rerank: true)
    refute(found(rerank: false).any? { it.key?('rerank_score') })
  end

  def test_a_near_tie_goes_to_the_confident_and_often_stated_memory
    plain  = memory('plain', similarity: 0.9, confidence: 0.2)
    strong = memory('strong', similarity: 0.89, confidence: 1.0, restated_count: 12)

    assert_equal [strong.id, plain.id], ids(rerank: true)
  end

  def test_a_clear_difference_stays_however_strong_the_adjustments
    clear  = memory('zebra crossing', similarity: 0.9, confidence: 0.0, occurred_at: @now - (900 * 86_400))
    recent = memory('something else', similarity: 0.89, confidence: 1.0, restated_count: 100, occurred_at: @now)

    assert_equal [clear.id, recent.id], ids(query: 'zebra crossing', rerank: true)
  end

  def test_the_moment_of_an_as_of_recall_is_the_one_ages_are_measured_from
    before = memory('before', similarity: 0.9, occurred_at: Time.utc(2020, 1, 1))
    near   = memory('near', similarity: 0.89, occurred_at: Time.utc(2020, 6, 1))

    assert_equal [near.id, before.id], ids(rerank: true, as_of: Time.utc(2020, 6, 2))
  end

  def test_ages_are_measured_from_now_when_it_is_given
    before = memory('before', similarity: 0.9, occurred_at: Time.utc(2020, 1, 1))
    near   = memory('near', similarity: 0.89, occurred_at: Time.utc(2020, 6, 1))

    assert_equal [near.id, before.id], ids(rerank: true, now: Time.utc(2020, 6, 2))
    assert_equal [near.id, before.id], ids(rerank: true, now: Time.utc(2020, 6, 2), as_of: Time.utc(2026, 1, 1))
  end

  def test_a_proposition_and_its_source_become_one_row
    source      = memory('Alice moved to Lisbon and sold her car', similarity: 0.8)
    proposition = memory('Alice moved to Lisbon', similarity: 0.9)
    other       = memory('Alice sold her car', similarity: 0.7)
    [proposition, other].each { derive(it, source) }

    rows = found(rerank: true)

    assert_equal([proposition.id, other.id], rows.map { it['id'] })
    assert_equal([[{ 'id' => source.id, 'content' => source.content }], nil], rows.map { it['collapsed'] })
  end

  def test_a_memory_a_digest_is_derived_from_is_not_collapsed
    digest = memory('digest', similarity: 0.9)
    source = memory('source', similarity: 0.8)
    HTM::Models::NodeLink.link(from: digest.id, to: source.id, kind: :derived_from, process: :archivist)

    assert_equal [digest.id, source.id], ids(rerank: true)
  end

  def test_collapsing_makes_room_below_the_limit
    source = memory('source', similarity: 0.8)
    derive(memory('proposition', similarity: 0.9), source)
    third = memory('third', similarity: 0.7)

    assert_equal third.id, ids(rerank: true, limit: 2).last
  end

  def test_diversity_uses_the_stored_embeddings
    HTM.config.rerank.diversity = 0.9
    first = memory('first', similarity: 0.95)
    copy  = memory('copy', similarity: 0.94)
    apart = node('apart', metadata: marked, embedding: HTM::SqlBuilder.sanitize_embedding([0.4, -0.9]), embedding_dimension: 2)

    assert_equal [first.id, apart.id, copy.id], ids(rerank: true)
  end

  def test_similarities_leave_out_what_cannot_be_compared
    zeros = node('zeros', metadata: marked, embedding: HTM::SqlBuilder.sanitize_embedding([0.0, 0.0]), embedding_dimension: 2)
    one   = memory('one', similarity: 1.0)
    away  = node('opposite', metadata: marked, embedding: HTM::SqlBuilder.sanitize_embedding([-1.0, 0.0]), embedding_dimension: 2)
    none  = node('none', metadata: marked)
    pairs = HTM::LongTermMemory::Reranker::Diversity.similarities([zeros, one, away, none].map(&:id))

    assert_equal({ [zeros.id, one.id] => 0.0, [zeros.id, away.id] => 0.0, [one.id, away.id] => 0.0 }, pairs)
  end

  def test_the_facts_and_the_similarities_take_one_query_each
    HTM.config.rerank.diversity = 0.5
    rows = Array.new(5) { memory("memory #{it}", similarity: 0.9 - (it / 100.0)) }.map { { 'id' => it.id, 'rrf_score' => 0.1 } }
    log = StringIO.new
    logger = Logger.new(log)
    HTM.db.loggers << logger
    reranker.call('q', rows, limit: 5)

    assert_equal 2, log.string.scan(/\bSELECT n\.id|WITH candidate/).size
    assert_equal 2, log.string.lines.grep(/INFO/).size
  ensure
    HTM.db.loggers.delete(logger)
  end

  # config.reranker

  def test_a_configured_reranker_decides_the_relevance
    memory('first', similarity: 0.9, occurred_at: Time.utc(2025, 3, 4, 12))
    second = memory('second', similarity: 0.8, occurred_at: Time.utc(2025, 3, 4, 12))
    asked = nil
    HTM.config.reranker = lambda do |query, texts|
      asked = [query, texts]
      texts.map { it.include?('second') ? 0.9 : 0.1 }
    end

    assert_equal second.id, ids(query: 'xylophone', rerank: true).first
    assert_equal ['xylophone', ["2025-03-04: first #{@marker}", "2025-03-04: second #{@marker}"]], asked
  end

  def test_a_failing_reranker_leaves_the_fused_relevance
    fused = [memory('first', similarity: 0.9).id, memory('second', similarity: 0.8).id]

    [->(*) { raise 'down' }, ->(*) { [7, 8] }].each do |failing|
      HTM.config.reranker = failing

      assert_equal fused, ids(rerank: true)
    end
  end

  def test_the_settings_are_part_of_the_cache_key
    @ltm = HTM::LongTermMemory.new(HTM::Database.default_config)
    old = memory('older', similarity: 0.9, occurred_at: @now - (90 * 86_400))
    new = memory('newer', similarity: 0.89, occurred_at: @now)
    assert_equal [new.id, old.id], ids(rerank: true)
    HTM.config.rerank.max_adjustment = 0.0

    assert_equal [old.id, new.id], ids(rerank: true)
    assert_equal [old.id, new.id], ids
  end

  def test_no_rows_is_no_work
    assert_empty reranker.call('q', [], limit: 5)
  end

  def test_explain_records_the_stage
    memory('only', similarity: 0.9)
    row = found(rerank: true, explain: true).first

    assert_equal [{ 'stage' => 'rerank', 'score' => row['rerank_score'] }], row['explain']['adjustments']
    assert_in_delta row['rerank_relevance'] * row['rerank_factor'], row['rerank_score']
    assert_empty found(explain: true).first['explain']['adjustments']
  end

  # recall's option and the settings

  def test_recall_reranks_hybrid_only_as_asked_or_configured
    query = ->(**options) { HTM::RecallQuery.build('t', **options).search_kwargs[:reranker] }

    assert_kind_of HTM::LongTermMemory::Reranker, query.call(strategy: :hybrid)
    assert_equal FUSED, query.call(strategy: :hybrid, rerank: false)
    assert_nil query.call(strategy: :vector)
    assert_nil query.call(strategy: :hybrid, with_relevance: true)

    HTM.config.rerank.enabled = false

    assert_equal FUSED, query.call(strategy: :hybrid)
    assert_kind_of HTM::LongTermMemory::Reranker, query.call(strategy: :hybrid, rerank: true)
  end

  def test_recall_refuses_a_rerank_it_cannot_do
    [{ strategy: :vector, rerank: true }, { strategy: :hybrid, with_relevance: true, rerank: true },
     { strategy: :hybrid, rerank: 'yes' }].each do |options|
      assert_raises(HTM::ValidationError) { HTM::RecallQuery.build('t', **options) }
    end
  end

  def test_settings_out_of_range_are_refused
    { candidates: 0, diversity: 1.1, max_adjustment: -0.1, recency_weight: -1 }.each do |name, value|
      config = HTM::Config.new
      config.rerank[name] = value

      error = assert_raises(Anyway::Config::ValidationError) { config.validate_settings! }
      assert_includes error.message, "rerank.#{name}"
    end
  end

  def test_a_reranker_that_cannot_be_called_is_refused
    config = HTM::Config.new
    config.reranker = 'not callable'

    assert_raises(HTM::ValidationError) { config.validate! }
  end

  private

  def reranker = HTM::LongTermMemory::Reranker.configured

  def marked = Sequel.pg_jsonb('rerank' => @marker)

  def memory(text, similarity:, **)
    node(text, metadata: marked, embedding: HTM::SqlBuilder.sanitize_embedding(self.class.vector(similarity)), embedding_dimension: 2, **)
  end

  def derive(proposition, source)
    HTM::Models::NodeLink.link(from: proposition.id, to: source.id, kind: :derived_from, process: :proposition_job)
  end

  def found(query: 'xylophone', limit: 50, as_of: nil, now: nil, rerank: false, **)
    filters = HTM::SearchFilters.build(metadata: { 'rerank' => @marker }, as_of:, now:)
    @ltm.search_hybrid(query:, limit:, embedding_service: FirstAxis, filters:,
                       reranker: HTM::LongTermMemory::Reranker.for(rerank), **)
  end

  def ids(**) = found(**).map { it['id'] }
end
