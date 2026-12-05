# frozen_string_literal: true

require "test_helper"

class TimeframeTest < Minitest::Test
  # Test valid? method
  def test_valid_nil
    assert HTM::Timeframe.valid?(nil)
  end

  def test_valid_auto_symbol
    assert HTM::Timeframe.valid?(:auto)
  end

  def test_valid_range
    assert HTM::Timeframe.valid?((Time.now - 3600)..Time.now)
  end

  def test_valid_date
    assert HTM::Timeframe.valid?(Date.today)
  end

  def test_valid_datetime
    assert HTM::Timeframe.valid?(DateTime.now)
  end

  def test_valid_time
    assert HTM::Timeframe.valid?(Time.now)
  end

  def test_valid_string
    assert HTM::Timeframe.valid?("last week")
  end

  def test_valid_array_of_ranges
    ranges = [
      (Time.now - 7200)..(Time.now - 3600),
      (Time.now - 1800)..Time.now
    ]
    assert HTM::Timeframe.valid?(ranges)
  end

  def test_invalid_integer
    refute HTM::Timeframe.valid?(123)
  end

  def test_invalid_hash
    refute HTM::Timeframe.valid?({ start: Time.now })
  end

  # Test normalize with nil
  def test_normalize_nil_returns_nil
    assert_nil HTM::Timeframe.normalize(nil)
  end

  # Test normalize with Range
  def test_normalize_range_passes_through
    range = (Time.now - 3600)..Time.now
    assert_equal range, HTM::Timeframe.normalize(range)
  end

  # Test normalize with Date
  def test_normalize_date_returns_day_range
    date = Date.new(2025, 11, 28)
    result = HTM::Timeframe.normalize(date)

    assert_kind_of Range, result
    assert_equal 2025, result.begin.year
    assert_equal 11, result.begin.month
    assert_equal 28, result.begin.day
    assert_equal 0, result.begin.hour
    assert_equal 0, result.begin.min

    assert_equal 2025, result.end.year
    assert_equal 11, result.end.month
    assert_equal 28, result.end.day
    assert_equal 23, result.end.hour
    assert_equal 59, result.end.min
  end

  # Test normalize with DateTime (treated same as Date)
  def test_normalize_datetime_returns_day_range
    datetime = DateTime.new(2025, 11, 28, 14, 30, 0)
    result = HTM::Timeframe.normalize(datetime)

    assert_kind_of Range, result
    # Should be entire day, not just from the datetime
    assert_equal 0, result.begin.hour
    assert_equal 23, result.end.hour
  end

  # Test normalize with Time (treated same as Date)
  def test_normalize_time_returns_day_range
    time = Time.new(2025, 11, 28, 10, 15, 30)
    result = HTM::Timeframe.normalize(time)

    assert_kind_of Range, result
    assert_equal 0, result.begin.hour
    assert_equal 23, result.end.hour
  end

  # Test normalize with String
  def test_normalize_string_parses_natural_language
    result = HTM::Timeframe.normalize("last week")

    refute_nil result
    # Should be a range approximately 7 days back
    assert_kind_of Range, result
    assert result.begin < result.end
  end

  def test_normalize_string_yesterday
    result = HTM::Timeframe.normalize("yesterday")

    refute_nil result
  end

  def test_normalize_string_few_days_ago
    result = HTM::Timeframe.normalize("few days ago")

    refute_nil result
    # The whole local day three days back
    day = Date.today - 3
    assert_equal Time.new(day.year, day.month, day.day)..Time.new(day.year, day.month, day.day, 23, 59, 59), result
  end

  # Test normalize with :auto
  def test_normalize_auto_returns_result_struct
    result = HTM::Timeframe.normalize(:auto, query: "what did we discuss last week about PostgreSQL")

    assert_kind_of HTM::Timeframe::Result, result
    assert_respond_to result, :timeframe
    assert_respond_to result, :query
    assert_respond_to result, :extracted
  end

  def test_normalize_auto_extracts_timeframe_and_cleans_query
    result = HTM::Timeframe.normalize(:auto, query: "what did we discuss last week about PostgreSQL")

    refute_nil result.timeframe
    assert_equal "what did we discuss about PostgreSQL", result.query
    assert_equal "last week", result.extracted
  end

  def test_normalize_auto_with_no_timeframe_in_query
    result = HTM::Timeframe.normalize(:auto, query: "show me notes about PostgreSQL")

    assert_nil result.timeframe
    assert_equal "show me notes about PostgreSQL", result.query
    assert_nil result.extracted
  end

  def test_normalize_auto_requires_query
    assert_raises(ArgumentError) do
      HTM::Timeframe.normalize(:auto)
    end
  end

  def test_normalize_auto_requires_non_empty_query
    assert_raises(ArgumentError) do
      HTM::Timeframe.normalize(:auto, query: "")
    end
  end

  # Test normalize with Array
  def test_normalize_array_of_ranges
    range1 = (Time.now - 7200)..(Time.now - 3600)
    range2 = (Time.now - 1800)..Time.now
    result = HTM::Timeframe.normalize([range1, range2])

    assert_kind_of Array, result
    assert_equal 2, result.length
    assert_equal range1, result[0]
    assert_equal range2, result[1]
  end

  def test_normalize_array_of_dates
    dates = [Date.new(2025, 11, 25), Date.new(2025, 11, 28)]
    result = HTM::Timeframe.normalize(dates)

    assert_kind_of Array, result
    assert_equal 2, result.length
    assert_kind_of Range, result[0]
    assert_kind_of Range, result[1]
  end

  def test_normalize_array_mixed_types
    items = [Date.new(2025, 11, 25), (Time.now - 3600)..Time.now]
    result = HTM::Timeframe.normalize(items)

    assert_kind_of Array, result
    assert_equal 2, result.length
  end

  def test_normalize_empty_array_raises
    assert_raises(ArgumentError) do
      HTM::Timeframe.normalize([])
    end
  end

  # Test error handling
  def test_normalize_invalid_type_raises
    assert_raises(ArgumentError) do
      HTM::Timeframe.normalize(123)
    end
  end

  def test_normalize_invalid_range_raises
    assert_raises(ArgumentError) do
      HTM::Timeframe.normalize(1..10)  # Not time-compatible
    end
  end

  def test_day_range_spans_the_whole_day_in_the_given_offset
    range = HTM::Timeframe.send(:day_range, 2025, 11, 25, 3600)

    assert_equal Time.new(2025, 11, 25, 0, 0, 0, 3600), range.begin
    assert_equal Time.new(2025, 11, 25, 23, 59, 59, 3600), range.end
    assert_equal 3600, range.begin.utc_offset
  end

  def test_time_compatible
    assert HTM::Timeframe.send(:time_compatible?, Time.now)
    assert HTM::Timeframe.send(:time_compatible?, Date.today)
    refute HTM::Timeframe.send(:time_compatible?, 1)
  end

  # Rolling windows end now and reach back the stated amount
  def test_rolling_windows_with_and_without_in_the
    {
      "last 30 days" => 30 * 86_400, "in the last 7 days" => 7 * 86_400, "past 7 days" => 7 * 86_400,
      "last 24 hours" => 86_400, "last two weeks" => 14 * 86_400, "past week" => 7 * 86_400,
      "last hour" => 3600, "past day" => 86_400
    }.each do |text, seconds|
      range = HTM::Timeframe.normalize(text)
      assert_in_delta Time.now.to_f, range.end.to_f, 5, text
      assert_in_delta seconds, (range.end - range.begin), 5, text
    end
  end

  def test_last_week_stays_the_previous_calendar_week
    range = HTM::Timeframe.normalize("last week")

    assert_equal 0, range.begin.hour
    assert_operator range.end, :<, Time.now
  end

  def test_units_ago_cover_the_whole_unit
    hour = HTM::Timeframe.normalize("an hour ago")
    moment = Time.now - 3600
    assert_equal Time.new(moment.year, moment.month, moment.day, moment.hour), hour.begin
    assert_equal hour.begin + 3599, hour.end

    month = HTM::Timeframe.normalize("1 month ago")
    first = Date.today << 1
    assert_equal Time.new(first.year, first.month, 1), month.begin
    assert_equal Time.new((Date.new(first.year, first.month, 1) >> 1).year, (Date.new(first.year, first.month, 1) >> 1).month, 1) - 1, month.end
  end

  def test_iso_date_string_is_that_day
    assert_equal Time.new(2026, 1, 1)..Time.new(2026, 1, 1, 23, 59, 59), HTM::Timeframe.normalize("2026-01-01")
  end

  def test_iso_range_string_covers_both_end_days
    assert_equal Time.new(2026, 3, 1)..Time.new(2026, 3, 31, 23, 59, 59), HTM::Timeframe.normalize("2026-03-01..2026-03-31")
    assert_equal Time.utc(2026, 3, 1, 10)..Time.utc(2026, 3, 2), HTM::Timeframe.normalize("2026-03-01T10:00:00Z..2026-03-02T00:00:00Z")
  end

  def test_whole_phrase_dates_parse
    assert_equal Time.new(2025, 3, 3), HTM::Timeframe.normalize("March 3, 2025").begin
  end

  def test_unrecognized_timeframe_raises
    ["all time", "gibberish here", "2026-02-30", "2026-03-01..soon"].each do |text|
      assert_raises(HTM::ValidationError, text) { HTM::Timeframe.normalize(text) }
    end
  end

  def test_blank_string_means_no_filter
    assert_nil HTM::Timeframe.normalize("  ")
  end

  def test_auto_without_a_time_phrase_means_no_filter
    result = HTM::Timeframe.normalize(:auto, query: "show me the billing notes")

    assert_nil result.timeframe
    assert_equal "show me the billing notes", result.query
  end

  def test_chronic_spans_end_before_the_next_period
    Time.stub(:now, Time.new(2026, 12, 5, 12)) do
      assert_equal Time.new(2026, 12, 4)..Time.new(2026, 12, 4, 23, 59, 59), HTM::Timeframe.normalize("yesterday")
      assert_equal Time.new(2026, 11, 30, 23, 59, 59), HTM::Timeframe.normalize("last month").end
    end
  end

  def test_exclusive_range_excludes_its_end
    stop  = Time.new(2026, 12, 1)
    range = HTM::Timeframe.normalize(Time.new(2026, 11, 1)...stop)

    refute_predicate range, :exclude_end?
    assert_operator range.end, :<, stop
    assert_in_delta stop.to_f, range.end.to_f, 0.001
    assert_equal [range], HTM::Timeframe.normalize([Time.new(2026, 11, 1)...stop])
  end
end
