# frozen_string_literal: true

require_relative 'test_helper'

class SkipWithoutDatabaseTest < Minitest::Test
  attr_writer :available

  def database_available? = @available

  def test_nothing_happens_with_a_database
    self.available = true

    assert_nil skip_without_database({ 'REQUIRE_TEST_DATABASE' => 'true' })
  end

  def test_a_test_is_skipped_without_one
    assert_raises(Minitest::Skip) { skip_without_database({}) }
  end

  def test_a_test_fails_without_one_when_it_is_required
    error = assert_raises(Minitest::Assertion) { skip_without_database({ 'REQUIRE_TEST_DATABASE' => 'true' }) }

    refute_kind_of Minitest::Skip, error
  end
end
