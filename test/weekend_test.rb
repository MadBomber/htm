# frozen_string_literal: true

require_relative 'test_helper'

# HTM::TimeframeExtractor::Weekend on fixed dates: the weekend of
# Sat 2026-12-05 / Sun 2026-12-06, the one before it (Nov 28/29) and the
# weekdays after it
class WeekendTest < Minitest::Test
  Weekend = HTM::TimeframeExtractor::Weekend

  THIS_WEEKEND = Time.new(2026, 12, 5)..Time.new(2026, 12, 6, 23, 59, 59)
  PREVIOUS     = Time.new(2026, 11, 28)..Time.new(2026, 11, 29, 23, 59, 59)
  BEFORE_THAT  = Time.new(2026, 11, 21)..Time.new(2026, 11, 22, 23, 59, 59)

  def at(day, hour = 12) = Time.new(2026, 12, day, hour)

  def test_this_weekend_is_the_one_in_progress_or_just_ended
    (5..11).each { |day| assert_equal THIS_WEEKEND, Weekend.this(at(day)), "Dec #{day}" }
  end

  def test_last_weekend_is_the_latest_one_that_has_ended
    assert_equal PREVIOUS, Weekend.ago(1, at(5)), 'Saturday'
    assert_equal PREVIOUS, Weekend.ago(1, at(6, 23)), 'late Sunday'
    (7..11).each { |day| assert_equal THIS_WEEKEND, Weekend.ago(1, at(day)), "Dec #{day}" }
  end

  def test_weekends_ago_count_back_a_week_each
    assert_equal BEFORE_THAT, Weekend.ago(2, at(6))
    assert_equal PREVIOUS, Weekend.ago(2, at(9))
  end

  def test_span_covers_saturday_and_sunday_only
    span = Weekend.span(Date.new(2026, 12, 5))

    assert_includes span, Time.new(2026, 12, 6, 23, 59, 59)
    refute_includes span, Time.new(2026, 12, 7)
  end

  def test_phrases_route_through_weekend
    Time.stub(:now, at(5)) do
      assert_equal PREVIOUS, HTM::TimeframeExtractor.extract('what did we do last weekend').timeframe
      assert_equal THIS_WEEKEND, HTM::TimeframeExtractor.extract('notes from this weekend').timeframe
      assert_equal BEFORE_THAT, HTM::TimeframeExtractor.extract('the weekend before last').timeframe
      assert_equal PREVIOUS, HTM::TimeframeExtractor.extract('one weekend ago').timeframe
    end
  end
end
