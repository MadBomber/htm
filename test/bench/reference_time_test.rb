# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'

# Time phrases resolved against a question's reference date, not today
class BenchReferenceTimeTest < Minitest::Test
  R = HTM::Bench::ReferenceTime
  THURSDAY = Date.new(2026, 2, 12)

  def test_last_week_is_the_sunday_to_saturday_before_the_reference_week
    assert_equal Date.new(2026, 2, 1)..Date.new(2026, 2, 7), R.days('last week', THURSDAY)
    assert_equal Date.new(2026, 2, 8)..THURSDAY, R.days('This week', THURSDAY)
  end

  def test_counted_phrases
    assert_equal Date.new(2026, 2, 10)..Date.new(2026, 2, 10), R.days('2 days ago', THURSDAY)
    assert_equal Date.new(2026, 2, 2)..THURSDAY, R.days('last 10 days', THURSDAY)
    assert_equal Date.new(2026, 1, 25)..Date.new(2026, 1, 31), R.days('2 weeks ago', THURSDAY)
  end

  def test_an_unknown_phrase_is_refused
    assert_raises(ArgumentError) { R.days('a fortnight back', THURSDAY) }
  end

  def test_the_timeframe_never_reaches_past_the_reference_date
    assert_equal R::EPOCH..Time.utc(2026, 2, 12, 23, 59, 59), R.timeframe(THURSDAY)
    assert_equal Time.utc(2026, 2, 11)..Time.utc(2026, 2, 11, 23, 59, 59), R.timeframe(THURSDAY, phrase: 'yesterday')
    assert_equal R.timeframe(THURSDAY), R.timeframe(THURSDAY, phrase: 'yesterday', mode: :bound)
  end
end
