# frozen_string_literal: true

require "test_helper"

class ObservabilityTest < Minitest::Test
  def setup
    HTM::Observability.reset_metrics!
  end

  def test_connection_pool_stats_when_connected
    skip_without_database
    return if skipped?

    stats = HTM::Observability.connection_pool_stats

    assert_includes %i[healthy warning critical exhausted], stats[:status]
    assert stats[:size].positive?, "Pool size should be positive"
    assert stats[:connections] >= 0, "Connections should be non-negative"
    assert stats[:in_use] >= 0, "In-use connections should be non-negative"
    assert stats[:available] >= 0, "Available connections should be non-negative"
    assert stats[:utilization] >= 0, "Utilization should be non-negative"
  end

  def test_circuit_breaker_stats
    # Reset circuit breakers to known state
    HTM::EmbeddingService.reset_circuit_breaker!
    HTM::TagService.reset_circuit_breaker!

    stats = HTM::Observability.circuit_breaker_stats

    assert_equal :closed, stats[:embedding_service][:state]
    assert_equal 0, stats[:embedding_service][:failure_count]

    assert_equal :closed, stats[:tag_service][:state]
    assert_equal 0, stats[:tag_service][:failure_count]
  end

  def test_record_and_retrieve_query_timings
    # Record some timings
    HTM::Observability.record_query_timing(10.5, query_type: :vector)
    HTM::Observability.record_query_timing(20.3, query_type: :fulltext)
    HTM::Observability.record_query_timing(15.7, query_type: :hybrid)

    stats = HTM::Observability.query_timing_stats

    assert_equal 3, stats[:sample_count]
    assert stats[:avg_ms].positive?
    assert stats[:min_ms].positive?
    assert stats[:max_ms] >= stats[:min_ms]
    assert stats[:p50_ms].positive?
    assert stats[:p95_ms].positive?
  end

  def test_record_embedding_timings
    HTM::Observability.record_embedding_timing(100.5)
    HTM::Observability.record_embedding_timing(150.3)

    stats = HTM::Observability.service_timing_stats

    assert_equal 2, stats[:embedding][:sample_count]
    assert stats[:embedding][:avg_ms].positive?
  end

  def test_record_tag_timings
    HTM::Observability.record_tag_timing(200.0)
    HTM::Observability.record_tag_timing(250.0)

    stats = HTM::Observability.service_timing_stats

    assert_equal 2, stats[:tag_extraction][:sample_count]
    assert stats[:tag_extraction][:avg_ms].positive?
  end

  def test_a_full_list_of_timings_drops_its_oldest_sample
    limit = HTM::Observability.instance_variable_get(:@max_timing_samples)
    HTM::Observability.record_tag_timing(1_000_000.0)
    limit.times { HTM::Observability.record_tag_timing(5.0) }

    stats = HTM::Observability.service_timing_stats[:tag_extraction]

    assert_equal limit, stats[:sample_count]
    assert_in_delta 5.0, stats[:max_ms]
  end

  def test_memory_stats
    stats = HTM::Observability.memory_stats

    assert stats.key?(:process_rss_mb)
    assert stats.key?(:gc_stats)
  end

  def test_health_check_when_connected
    skip_without_database
    return if skipped?

    # Reset circuit breakers for clean test
    HTM::EmbeddingService.reset_circuit_breaker!
    HTM::TagService.reset_circuit_breaker!

    health = HTM::Observability.health_check

    assert health.key?(:healthy)
    assert health.key?(:checks)
    assert health.key?(:issues)
    assert health.key?(:checked_at)

    # If database is connected, should pass basic checks
    assert health[:checks][:database], "Database check should pass"
  end

  def test_healthy_returns_boolean
    skip_without_database
    return if skipped?

    result = HTM::Observability.healthy?
    assert [true, false].include?(result), "healthy? should return boolean"
  end

  def test_collect_all_returns_comprehensive_stats
    skip_without_database
    return if skipped?

    stats = HTM::Observability.collect_all

    assert stats.key?(:connection_pool)
    assert stats.key?(:cache)
    assert stats.key?(:circuit_breakers)
    assert stats.key?(:query_timings)
    assert stats.key?(:service_timings)
    assert stats.key?(:memory_usage)
    assert stats.key?(:collected_at)
  end

  def test_reset_metrics_clears_all_timings
    # Record some data
    HTM::Observability.record_query_timing(10.0)
    HTM::Observability.record_embedding_timing(100.0)
    HTM::Observability.record_tag_timing(200.0)

    # Verify data exists
    assert HTM::Observability.query_timing_stats[:sample_count].positive?

    # Reset
    HTM::Observability.reset_metrics!

    # Verify data cleared
    assert_equal 0, HTM::Observability.query_timing_stats[:sample_count]
    assert_equal 0, HTM::Observability.service_timing_stats[:embedding][:sample_count]
    assert_equal 0, HTM::Observability.service_timing_stats[:tag_extraction][:sample_count]
  end

  def test_timing_stats_handles_empty_data
    stats = HTM::Observability.query_timing_stats

    assert_equal 0, stats[:sample_count]
    refute stats.key?(:avg_ms)
  end

  def test_pool_status_by_waiting_threads
    assert_equal :healthy, HTM::Observability.send(:pool_status, 10, 0)
    assert_equal :critical, HTM::Observability.send(:pool_status, 10, 3)
    assert_equal :exhausted, HTM::Observability.send(:pool_status, 10, 6)
  end

  def test_pool_stats_reports_utilization_from_waiting_threads
    stats = HTM::Observability.send(:pool_stats, 10, 10, 2)

    assert_equal 20.0, stats[:utilization]
    assert_equal :critical, stats[:status]
    assert_equal 0.0, HTM::Observability.send(:pool_stats, 10, 10, 0)[:utilization]
  end

  def test_circuit_result_flags_an_open_breaker
    assert_equal [[:tag_circuit, true], nil],
                 HTM::Observability.send(:circuit_result, :tag_service, { state: :closed })
    assert_equal [[:tag_circuit, false], 'Tag service circuit breaker open'],
                 HTM::Observability.send(:circuit_result, :tag_service, { state: :open })
  end

  def test_percentile_interpolates_between_samples
    assert_equal 2.5, HTM::Observability.send(:percentile, [1.0, 2.0, 3.0, 4.0], 50)
    assert_equal 3.0, HTM::Observability.send(:percentile, [1.0, 2.0, 3.0, 4.0, 5.0], 50)
  end
end
