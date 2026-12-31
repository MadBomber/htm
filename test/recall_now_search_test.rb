# frozen_string_literal: true

require_relative 'test_helper'

# recall(now:) against the database: what a replayed question can see
class RecallNowSearchTest < Minitest::Test
  # A Wednesday
  NOW = Time.utc(2026, 2, 18, 15, 30)

  def setup
    skip_without_database
    configure_htm_with_mocks
    @marker = "replay#{SecureRandom.hex(5)}"
    @htm = HTM.new(robot_name: "Recall Now #{SecureRandom.hex(4)}")
    @before = remember('before', Time.utc(2026, 2, 11, 12))
    @recent = remember('recent', NOW - 0.5)
    @after = remember('after', Time.utc(2026, 2, 20))
  end

  def teardown
    HTM::Models::Node.with_deleted.where(id: [@before, @recent, @after].compact).each(&:delete) if @marker
    reset_htm_configuration
  end

  def test_without_now_everything_is_found
    assert_equal [@before, @recent, @after], recalled
  end

  def test_fulltext_search_leaves_out_what_came_after_now
    assert_equal [@before, @recent], recalled(strategy: :fulltext, now: NOW)
  end

  def test_vector_search_leaves_out_what_came_after_now
    assert_equal [@before, @recent], recalled(strategy: :vector, now: NOW)
  end

  def test_hybrid_search_leaves_out_what_came_after_now
    assert_equal [@before, @recent], recalled(strategy: :hybrid, now: NOW)
  end

  def test_auto_measures_the_phrase_from_now
    assert_equal [@before], recalled("#{@marker} last week", timeframe: :auto, now: NOW)
  end

  def test_an_explicit_timeframe_decides_alone
    assert_equal [@after], recalled(timeframe: Time.utc(2026, 2, 19)..Time.utc(2026, 2, 21), now: NOW)
  end

  def test_the_recorded_axis_bounds_when_it_was_stored
    assert_empty recalled(time_axis: :recorded, now: NOW)
  end

  def test_replayed_questions_do_not_share_cached_results
    assert_equal [@before], recalled(now: NOW - 1)
    assert_equal [@before, @recent], recalled(now: NOW)
    assert_equal [@before], recalled(now: NOW - 0.75)
  end

  def test_a_repeated_question_hits_the_cache_without_now
    assert_equal recalled, recalled
    assert_equal 1, cache_hits
  end

  def test_a_repeated_question_hits_the_cache_with_the_same_now
    assert_equal recalled(now: NOW), recalled(now: NOW)
    assert_equal 1, cache_hits
  end

  def test_relevance_ages_memories_from_now
    asked_then = relevance(now: NOW)

    assert_operator asked_then[@recent], :>, asked_then[@before]
    assert_operator asked_then[@recent], :>, relevance[@recent]
  end

  private

  def remember(text, occurred_at) = @htm.remember("#{@marker} #{text} the deploy", occurred_at:, metadata: { replay: @marker })

  def recalled(topic = @marker, **) = @htm.recall(topic, raw: true, metadata: { replay: @marker }, **).map { it['id'] }.sort

  def relevance(**) = @htm.recall(@marker, with_relevance: true, raw: true, metadata: { replay: @marker }, **).to_h { [it['id'], it['relevance']] }

  def cache_hits = @htm.long_term_memory.stats.dig(:cache, :hits)
end
