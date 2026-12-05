# frozen_string_literal: true

require_relative 'test_helper'

# HTM::TimeframeExtractor::UnitSpan at fixed moments
class UnitSpanTest < Minitest::Test
  Span = HTM::TimeframeExtractor::UnitSpan

  # Wednesday 2026-01-14 10:30:45 local time
  NOW = Time.new(2026, 1, 14, 10, 30, 45)

  def test_unit_names_are_singular_and_counts_integers
    span = Span.new(count: '3', unit: 'Days')

    assert_equal 3, span.count
    assert_equal 'day', span.unit
    assert_equal 3 * 86_400, span.seconds
  end

  def test_rolling_ends_now
    assert_equal (NOW - (30 * 86_400))..NOW, Span.new(count: 30, unit: 'days').rolling(NOW)
  end

  def test_days_ago_is_that_whole_day
    assert_equal Time.new(2026, 1, 11)..Time.new(2026, 1, 11, 23, 59, 59), ago(3, 'days')
  end

  def test_weeks_ago_follow_week_start
    assert_equal Time.new(2025, 12, 28)..Time.new(2026, 1, 3, 23, 59, 59), ago(2, 'weeks')
    assert_equal Time.new(2025, 12, 29)..Time.new(2026, 1, 4, 23, 59, 59), ago(2, 'weeks', week_start: :monday)
  end

  def test_months_ago_cross_the_year
    assert_equal Time.new(2025, 12, 1)..Time.new(2025, 12, 31, 23, 59, 59), ago(1, 'month')
    assert_equal Time.new(2025, 2, 1)..Time.new(2025, 2, 28, 23, 59, 59), ago(11, 'months')
  end

  def test_years_ago_is_that_calendar_year
    assert_equal Time.new(2024, 1, 1)..Time.new(2024, 12, 31, 23, 59, 59), ago(2, 'years')
  end

  def test_clock_units_ago_are_that_hour_minute_or_second
    assert_equal Time.new(2026, 1, 14, 8)..Time.new(2026, 1, 14, 8, 59, 59), ago(2, 'hours')
    assert_equal Time.new(2026, 1, 14, 10, 25)..Time.new(2026, 1, 14, 10, 25, 59), ago(5, 'minutes')
    assert_equal Time.new(2026, 1, 14, 10, 30, 35)..Time.new(2026, 1, 14, 10, 30, 35), ago(10, 'seconds')
  end

  def test_parse_tells_rolling_from_ago
    assert_in_delta 7 * 86_400, width(Span.parse('past 7 days')), 1
    assert_in_delta 86_400, width(Span.parse('last day')), 1
    assert_in_delta 7 * 86_400, width(Span.parse('in the past week')), 1
    assert_equal Date.today - 2, Span.parse('2 days ago').begin.to_date
  end

  def test_parse_ignores_other_text
    assert_nil Span.parse('last week')
    assert_nil Span.parse('notes from 2 days ago')
    assert_nil Span.parse('yesterday')
  end

  private

  def ago(count, unit, week_start: :sunday) = Span.new(count:, unit:).ago(week_start:, now: NOW)

  def width(range) = range.end - range.begin
end
