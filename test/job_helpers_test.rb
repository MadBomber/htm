# frozen_string_literal: true

require "test_helper"
require "minitest/mock"
require "stringio"
require "logger"

# HTM::Jobs::LlmCallTimer and HTM::Jobs::FailureLogging, shared by the background jobs
class JobHelpersTest < Minitest::Test
  # Collects what an instrument was asked to record
  class Recorder
    attr_reader :calls

    def initialize = @calls = []
    def add(value, attributes:) = @calls << [value, attributes]
    def record(value, attributes:) = @calls << [value, attributes]
  end

  # A job class built only for these tests
  class SampleJob
    extend HTM::Jobs::FailureLogging

    def self.failure(node_id, error, known: {}) = log_failure(node_id, error, known:)
    def self.circuit_open(node_id) = log_circuit_open(node_id)
  end

  def setup
    @counter = Recorder.new
    @latency = Recorder.new
  end

  def test_timer_stringifies_the_provider
    timer = HTM::Jobs::LlmCallTimer.start(job: 'tags', latency: :tag_latency, provider: :lms)

    assert_equal 'lms', timer.provider
  end

  def test_elapsed_ms_measures_from_the_start
    timer = HTM::Jobs::LlmCallTimer.new(job: 'tags', latency: :tag_latency, provider: 'lms', started_at: 10.0)

    assert_equal 250, timer.elapsed_ms(10.25)
  end

  def test_success_records_latency_and_count
    timer = HTM::Jobs::LlmCallTimer.start(job: 'tags', latency: :tag_latency, provider: :lms)
    with_instruments { timer.success }

    assert_equal [{ 'provider' => 'lms', 'status' => 'success' }], @latency.calls.map(&:last)
    assert_equal [[1, { 'job' => 'tags', 'status' => 'success' }]], @counter.calls
  end

  def test_error_records_latency_and_count
    timer = HTM::Jobs::LlmCallTimer.start(job: 'embedding', latency: :tag_latency, provider: :lms)
    with_instruments { timer.error }

    assert_equal 1, @latency.calls.size
    assert_equal [[1, { 'job' => 'embedding', 'status' => 'error' }]], @counter.calls
  end

  def test_circuit_open_records_only_a_count
    timer = HTM::Jobs::LlmCallTimer.start(job: 'tags', latency: :tag_latency, provider: :lms)
    with_instruments { timer.circuit_open }

    assert_empty @latency.calls
    assert_equal [[1, { 'job' => 'tags', 'status' => 'circuit_open' }]], @counter.calls
  end

  def test_measure_records_how_the_call_ended
    timer = HTM::Jobs::LlmCallTimer.start(job: 'tags', latency: :tag_latency, provider: :lms)
    with_instruments do
      assert_equal(7, timer.measure { 7 })
      assert_raises(HTM::TagError) { timer.measure { raise HTM::TagError, 'bad' } }
      assert_raises(HTM::CircuitBreakerOpenError) { timer.measure { raise HTM::CircuitBreakerOpenError, 'open' } }
    end

    assert_equal(%w[success error circuit_open], @counter.calls.map { |_count, attributes| attributes['status'] })
  end

  def test_log_failure_uses_the_label_for_known_errors
    log = capture_log { SampleJob.failure(7, HTM::TagError.new('bad'), known: { HTM::TagError => 'Failed' }) }

    assert_includes log, 'SampleJob: Failed for node 7: bad'
  end

  def test_log_failure_reports_other_errors_as_unexpected
    log = capture_log { SampleJob.failure(7, ArgumentError.new('oops')) }

    assert_includes log, 'SampleJob: Unexpected error for node 7: ArgumentError - oops'
  end

  def test_log_circuit_open
    log = capture_log { SampleJob.circuit_open(7) }

    assert_includes log, 'SampleJob: Circuit breaker open for node 7'
  end

  private

  def with_instruments(&)
    HTM::Telemetry.stub(:job_counter, @counter) do
      HTM::Telemetry.stub(:tag_latency, @latency, &)
    end
  end

  def capture_log(&)
    output = StringIO.new
    HTM.stub(:logger, Logger.new(output), &)
    output.string
  end
end
