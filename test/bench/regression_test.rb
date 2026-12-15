# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'

# The regression check: the baseline run of the larkspur corpus against the
# test database must stay at or above bench/thresholds.json. A change to
# search or enrichment that costs recall fails here.
#
# A run empties its database. Here it runs inside a transaction that is
# rolled back (TRUNCATE is transactional in PostgreSQL), so whatever the
# test database held is there again afterwards.
class BenchRegressionTest < Minitest::Test
  B = HTM::Bench

  def setup
    skip_without_database
  end

  def teardown
    reset_htm_configuration
  end

  def test_the_baseline_stays_above_the_recorded_thresholds
    before = B::Database.node_count
    result = HTM.db.transaction(rollback: :always) { baseline }

    assert_empty B::Thresholds.failures(result, B::Thresholds.load)
    assert_equal before, B::Database.node_count
  end

  private

  def baseline
    corpus = B::Adapters.load(:native, B::CommandLine::DEFAULT_CORPUS)
    settings = B::Settings.build
    B::Result.build(run_id: 'regression', corpus:, settings:, run: B::Runner.new(corpus:, settings:).call, stamp: {})
  end
end
