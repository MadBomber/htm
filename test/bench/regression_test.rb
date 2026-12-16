# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../../bench/lib/htm_bench'

# The regression check: the baseline run of one LoCoMo conversation against
# the test database must stay at or above that conversation's thresholds in
# bench/thresholds.json. A change to search or enrichment that costs recall
# fails here. `asgard bench check` checks all ten conversations.
#
# LoCoMo is never in the repository, and this test never downloads it: it
# is skipped until `asgard bench fetch` has.
#
# A run empties its database. Here it runs inside a transaction that is
# rolled back (TRUNCATE is transactional in PostgreSQL), so whatever the
# test database held is there again afterwards.
class BenchRegressionTest < Minitest::Test
  B = HTM::Bench
  CONVERSATION = 'conv-30'

  def setup
    skip "LoCoMo is not downloaded (#{B::Dataset.path}); `asgard bench fetch` downloads it" unless B::Dataset.present?
    skip_without_database
  end

  def teardown
    reset_htm_configuration
  end

  def test_the_baseline_stays_above_the_recorded_thresholds
    before = B::Database.node_count
    result = HTM.db.transaction(rollback: :always) { baseline }

    assert_equal [CONVERSATION], result.dig('metrics', 'by_subset').keys
    assert_empty B::Thresholds.failures(result, B::Thresholds.load)
    assert_equal before, B::Database.node_count
  end

  private

  def baseline
    corpora = B::Adapters.load(:locomo, "#{B::Dataset.path}##{CONVERSATION}")
    settings = B::Settings.build
    runs = corpora.map { B::Runner.new(corpus: it, settings:).call }
    B::Result.build(run_id: 'regression', corpora:, settings:, run: B::Runner.pool(runs), stamp: {})
  end
end
