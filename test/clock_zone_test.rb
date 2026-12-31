# frozen_string_literal: true

require_relative 'test_helper'

# HTM::ClockZone: PostgreSQL's name for the zone Ruby runs in
class ClockZoneTest < Minitest::Test
  def setup = skip_without_database

  def test_the_zone_of_the_process_is_found_by_its_clock
    %w[Europe/Berlin America/St_Johns Australia/Lord_Howe UTC].each do |name|
      in_zone(name) { assert_equal name, HTM::ClockZone.local }
    end
  end

  def test_a_zone_without_a_name_postgresql_knows_is_found_by_its_offsets
    in_zone('EST5EDT,M3.2.0,M11.1.0') { assert_same_clock HTM::ClockZone.local }
  end

  def test_without_tz_the_machine_decides
    in_zone(nil) { assert_same_clock HTM::ClockZone.local }
  end

  def test_names_are_checked_whatever_their_case
    assert_equal 'Europe/Berlin', HTM::ClockZone.name!('europe/berlin')
    assert_raises(HTM::ValidationError) { HTM::ClockZone.name!('Mars/Phobos') }
  end

  private

  def in_zone(name)
    before = ENV.fetch('TZ', nil)
    ENV['TZ'] = name
    yield
  ensure
    ENV['TZ'] = before
  end

  def assert_same_clock(zone)
    [Time.utc(2025, 1, 15, 12), Time.utc(2025, 7, 15, 12)].each do |moment|
      shown = HTM.db.get(Sequel.lit("to_char(?::timestamptz AT TIME ZONE ?, 'YYYY-MM-DD HH24:MI')", moment.iso8601, zone))

      assert_equal moment.localtime.strftime('%F %H:%M'), shown
    end
  end
end
