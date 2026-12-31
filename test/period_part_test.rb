# frozen_string_literal: true

require_relative 'test_helper'
require 'minitest/mock'

# Parts of a named period: "the last week of August 2023" holds the words
# "last week" and means something else
class PeriodPartTest < Minitest::Test
  # A Wednesday
  NOW = Time.utc(2026, 2, 18, 15, 30)

  RESOLVED = {
    # weeks, weekends, days and weekdays of a month
    'the last week of August 2023'         => %w[2023-08-25 2023-08-31],
    'in the last week of October 2023'     => %w[2023-10-25 2023-10-31],
    'last week in August 2023'             => %w[2023-08-25 2023-08-31],
    'the first week of August 2023'        => %w[2023-08-01 2023-08-07],
    'in the last two weeks of August 2023' => %w[2023-08-18 2023-08-31],
    'the last few days of Aug. 2023'       => %w[2023-08-29 2023-08-31],
    'the first weekend of August 2023'     => %w[2023-08-05 2023-08-06],
    'the second weekend of August 2023'    => %w[2023-08-12 2023-08-13],
    'the last weekend of August 2023'      => %w[2023-08-26 2023-08-27],
    'the last day of February 2024'        => %w[2024-02-29 2024-02-29],
    'the second day of March, 2025'        => %w[2025-03-02 2025-03-02],
    'last Friday of March 2025'            => %w[2025-03-28 2025-03-28],
    'the second Monday of May 2025'        => %w[2025-05-12 2025-05-12],
    # halves share the middle day of an odd number
    'the first half of September 2022'     => %w[2022-09-01 2022-09-15],
    'the second half of September 2022'    => %w[2022-09-16 2022-09-30],
    'the first half of August 2023'        => %w[2023-08-01 2023-08-16],
    'the second half of August 2023'       => %w[2023-08-16 2023-08-31],
    # quarters and years
    'the last week of Q3 2025'             => %w[2025-09-24 2025-09-30],
    'the last month of the last quarter of 2025' => %w[2025-12-01 2025-12-31],
    'the first week of the second quarter of 2025' => %w[2025-04-01 2025-04-07],
    'the first half of 2025'               => %w[2025-01-01 2025-06-30],
    'the second half of 2025'              => %w[2025-07-01 2025-12-31],
    'the last quarter of 2025'             => %w[2025-10-01 2025-12-31],
    'last month of 2025'                   => %w[2025-12-01 2025-12-31],
    'the last day of 2025'                 => %w[2025-12-31 2025-12-31],
    # relative periods
    'the last week of last month'          => %w[2026-01-25 2026-01-31],
    'last day of last month'               => %w[2026-01-31 2026-01-31],
    'the first week of this year'          => %w[2026-01-01 2026-01-07],
    'the second half of last year'         => %w[2025-07-01 2025-12-31],
    'the last week of last quarter'        => %w[2025-12-25 2025-12-31],
    'the first day of last week'           => %w[2026-02-08 2026-02-08],
    'the last week of August last year'    => %w[2025-08-25 2025-08-31],
    # without a year: the latest that has begun
    'the last week of August'              => %w[2025-08-25 2025-08-31],
    'the last week in August'              => %w[2025-08-25 2025-08-31],
    'the first half of January'            => %w[2026-01-01 2026-01-16],
    'the first two weeks of February'      => %w[2026-02-01 2026-02-14],
    'the last week of February'            => %w[2025-02-22 2025-02-28],
    'the last week of Q4'                  => %w[2025-12-25 2025-12-31]
  }.freeze

  UNCLEAR = [
    'the second week of November 2023',         # days 8 to 14, or the second calendar week
    'the first weekend of October 2023',        # the 1st is a Sunday
    'the last weekend of September 2023',       # the 30th is a Saturday
    'the fifth Friday of June 2025',            # there is none
    'the last six weeks of June 2025',          # longer than June
    'the second two weeks of June 2025',
    'the past week of August 2023',
    'last night of August 2023',
    'the last hour of 2025',
    'last year of 2025',
    'last week in August',                      # last week, which was in August?
    'the last day of the month',
    'the last week of the year',
    'the last week of early August 2023',
    'the last week of August 15',
    'last weekend before April 10, 2023',
    'last week before 23 January, 2023',
    'last Friday on 23 January, 2022',
    'last week after 2023-01-23',
    'before the last week of August 2023',
    'until the last week of May 2025',
    'from March to the last week of May 2025',
    'the last week of August 2023 to mid September',
    'last week of May-June 2023',
    'between the first week of May 2025 and the last week of May 2025',
    'the first week of May 2025 or the first week of June 2025'
  ].freeze

  # Not a part of a named period: read as before
  UNCHANGED = {
    'last week'                  => ['last week', '2026-02-08 00:00:00', '2026-02-14 23:59:59'],
    'last week of work'          => ['last week', '2026-02-08 00:00:00', '2026-02-14 23:59:59'],
    'the last week of testing'   => ['last week', '2026-02-08 00:00:00', '2026-02-14 23:59:59'],
    'last week of the project'   => ['last week', '2026-02-08 00:00:00', '2026-02-14 23:59:59'],
    'last week of the year-long' => ['last week', '2026-02-08 00:00:00', '2026-02-14 23:59:59'],
    'last week, in August'       => ['last week', '2026-02-08 00:00:00', '2026-02-14 23:59:59'],
    'last week on Monday'        => ['last week', '2026-02-08 00:00:00', '2026-02-14 23:59:59'],
    'last weekend'               => ['last weekend', '2026-02-14 00:00:00', '2026-02-15 23:59:59'],
    'last weekend of skiing'     => ['last weekend', '2026-02-14 00:00:00', '2026-02-15 23:59:59'],
    'last month'                 => ['last month', '2026-01-01 00:00:00', '2026-01-31 23:59:59'],
    'last year in August'        => ['last year', '2025-01-01 00:00:00', '2025-12-31 23:59:59'],
    'last Friday'                => ['last Friday', '2026-02-13 00:00:00', '2026-02-13 23:59:59'],
    'last day of vacation'       => ['last day', '2026-02-17 15:30:00', '2026-02-18 15:30:00'],
    'in the last two weeks'      => ['in the last two weeks', '2026-02-04 15:30:00', '2026-02-18 15:30:00'],
    'last few days of work'      => ['last few days', '2026-02-15 15:30:00', '2026-02-18 15:30:00']
  }.freeze

  def test_parts_with_clear_dates_are_resolved
    RESOLVED.each do |phrase, (first, last)|
      result = extract("what did we deploy #{phrase}?")

      assert_equal Time.utc(*ymd(first))..(Time.utc(*ymd(last)) + 86_399), result.timeframe, phrase
      assert_equal 'what did we deploy?', result.query.sub(' ?', '?'), phrase
      assert_equal result.timeframe, HTM::TimeframeExtractor.parse(phrase, now: NOW), phrase
      assert HTM::TimeframeExtractor.temporal?(phrase), phrase
    end
  end

  def test_parts_without_clear_dates_are_left_in_the_query
    UNCLEAR.each do |phrase|
      question = "what did we deploy #{phrase}?"
      result = extract(question)

      assert_nil result.timeframe, phrase
      assert_nil result.original_expression, phrase
      assert_equal question, result.query
      assert_nil HTM::TimeframeExtractor.parse(phrase, now: NOW), phrase
    end
  end

  def test_an_unclear_timeframe_string_is_an_error_not_a_wrong_range
    assert_raises(HTM::ValidationError) { HTM::Timeframe.normalize('the second week of March 2025', now: NOW) }
    assert_equal Time.utc(2023, 8, 25), HTM::Timeframe.normalize('the last week of August 2023', now: NOW).begin
  end

  def test_other_phrases_are_read_as_before
    UNCHANGED.each do |phrase, (expression, first, last)|
      result = HTM.configuration.stub(:week_start, :sunday) { extract("notes #{phrase}") }

      assert_equal expression, result.original_expression, phrase
      assert_equal [first, last], result.timeframe.then { [it.begin, it.end] }.map { it.strftime('%F %T') }, phrase
    end
  end

  def test_since_a_part_runs_from_its_start_to_now
    result = extract('changes since the last week of August 2023')

    assert_equal Time.utc(2023, 8, 25)..NOW, result.timeframe
    assert_equal 'changes', result.query
    assert_nil extract('changes since the last week of August 2030').timeframe
  end

  def test_a_period_without_a_year_is_the_latest_whose_part_has_begun
    { Time.utc(2025, 8, 24) => 2024, Time.utc(2025, 8, 25) => 2025, Time.utc(2026, 7, 31) => 2025 }.each do |now, year|
      assert_equal Time.utc(year, 8, 25), extract('the last week of August', now:).timeframe.begin
    end
  end

  def test_the_range_is_in_the_zone_of_now
    tokyo = Time.new(2026, 2, 18, 9, 0, 0, '+09:00')
    range = extract('the last week of August 2023', now: tokyo).timeframe

    assert_equal Time.new(2023, 8, 25, 0, 0, 0, '+09:00'), range.begin
    assert_equal 9 * 3600, range.end.utc_offset
  end

  def test_a_relative_week_starts_on_the_configured_day
    range = HTM.configuration.stub(:week_start, :monday) { extract('the first day of last week').timeframe }

    assert_equal Time.utc(2026, 2, 9), range.begin
  end

  private

  def extract(text, now: NOW) = HTM::TimeframeExtractor.extract(text, now:)

  def ymd(date) = date.split('-').map(&:to_i)
end
