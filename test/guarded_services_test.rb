# frozen_string_literal: true

require_relative 'test_helper'
require 'minitest/mock'

# HTM::CircuitBreaker.from_config, HTM::CircuitBreaker::Guarded and the
# Observability report built on them. None of these touches the database.
class GuardedServicesTest < Minitest::Test
  # A service class built only for these tests
  class SampleLlmService
    extend HTM::CircuitBreaker::Guarded
  end

  Thresholds = Struct.new(:circuit_breaker_failure_threshold, :circuit_breaker_reset_timeout,
                          :circuit_breaker_half_open_max_calls)

  def teardown
    [HTM::EmbeddingService, HTM::TagService, HTM::PropositionService, HTM::EntityService,
     HTM::EntityDisambiguator, SampleLlmService].each(&:reset_circuit_breaker!)
  end

  # CircuitBreaker.from_config

  def test_from_config_copies_the_configured_thresholds
    breaker = HTM::CircuitBreaker.from_config('sample', Thresholds.new(2, 9, 4))
    stats = breaker.stats

    assert_equal 'sample', stats[:name]
    assert_equal 2, stats[:failure_threshold]
    assert_equal 9, stats[:reset_timeout]
  end

  # Guarded

  def test_circuit_breaker_name_is_the_snake_case_class_name
    assert_equal 'sample_llm_service', SampleLlmService.circuit_breaker_name
    assert_equal 'embedding_service', HTM::EmbeddingService.circuit_breaker_name
    assert_equal 'proposition_service', HTM::PropositionService.circuit_breaker_name
  end

  def test_circuit_breaker_is_built_once_and_named_after_the_service
    breaker = SampleLlmService.circuit_breaker

    assert_same breaker, SampleLlmService.circuit_breaker
    assert_equal 'sample_llm_service', breaker.name
  end

  def test_each_service_has_its_own_circuit_breaker
    refute_same HTM::EmbeddingService.circuit_breaker, HTM::TagService.circuit_breaker
  end

  def test_reset_circuit_breaker_closes_an_open_breaker
    trip(SampleLlmService.circuit_breaker)
    assert SampleLlmService.circuit_breaker.open?

    SampleLlmService.reset_circuit_breaker!

    assert SampleLlmService.circuit_breaker.closed?
  end

  def test_failing_as_passes_the_value_and_the_expected_errors_through
    assert_equal 42, SampleLlmService.failing_as(HTM::EntityError, 'Sample failed') { 42 }
    assert_raises(HTM::CircuitBreakerOpenError) do
      SampleLlmService.failing_as(HTM::EntityError, 'Sample failed') { raise HTM::CircuitBreakerOpenError, 'open' }
    end
    error = assert_raises(HTM::EntityError) do
      SampleLlmService.failing_as(HTM::EntityError, 'Sample failed') { raise HTM::EntityError, 'as is' }
    end

    assert_equal 'as is', error.message
  end

  def test_failing_as_logs_and_wraps_any_other_error
    logged = []

    error = HTM.logger.stub(:error, ->(message) { logged << message }) do
      assert_raises(HTM::EntityError) do
        SampleLlmService.failing_as(HTM::EntityError, 'Sample failed') { raise 'boom' }
      end
    end

    assert_equal 'Sample failed: boom', error.message
    assert_equal ['SampleLlmService: Sample failed: boom'], logged
  end

  # Observability

  def test_circuit_breaker_stats_covers_every_guarded_service
    stats = HTM::Observability.circuit_breaker_stats

    assert_equal %i[embedding_service tag_service proposition_service entity_service entity_disambiguator], stats.keys
    stats.each_value do |service_stats|
      assert_equal %i[state failure_count last_failure_time], service_stats.keys
    end
  end

  def test_health_check_reports_an_open_proposition_breaker
    trip(HTM::PropositionService.circuit_breaker)
    checks, issues = HTM::Observability.send(:circuit_breaker_health)

    assert_equal false, checks[:proposition_circuit]
    assert_equal true, checks[:embedding_circuit]
    assert_equal true, checks[:tag_circuit]
    assert_equal ['Proposition service circuit breaker open'], issues
  end

  private

  def trip(breaker)
    HTM.logger.stub(:warn, nil) do
      breaker.stats[:failure_threshold].times do
        breaker.call { raise StandardError, 'down' }
      rescue StandardError
        nil
      end
    end
  end
end
