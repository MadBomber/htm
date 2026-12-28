# frozen_string_literal: true

require_relative 'test_helper'
require 'active_job'
require 'fileutils'
require 'minitest/mock'
require 'stringio'
require 'tmpdir'

# What a queue does with a failed HTM job: Runner, ActiveJobRunner on
# ActiveJob's test and inline adapters, and SidekiqRunner's settings
class JobRetryTest < Minitest::Test
  Runner = HTM::Jobs::Runner
  JOB = 'HTM::Jobs::FailingTestJob'
  RESET = HTM.configuration.circuit_breaker_reset_timeout

  # An HTM job that raises the errors in @errors, one per run, then succeeds
  def setup
    skip_without_database
    errors = @errors = []
    runs = @runs = []
    job = Module.new do
      define_singleton_method(:perform) do |**params|
        runs << params
        (error = errors.shift) ? raise(error) : :done
      end
    end
    HTM::Jobs.const_set(:FailingTestJob, job)
    ActiveJob::Base.logger = Logger.new(IO::NULL)
    @log = StringIO.new
  end

  def teardown
    HTM::Jobs.send(:remove_const, :FailingTestJob) if @runs
    ActiveJob::Base.queue_adapter = :inline
  end

  # Runner

  def test_a_temporary_failure_reaches_the_queue_and_is_logged_once
    @errors << open_circuit

    logged { assert_raises(HTM::CircuitBreakerOpenError) { Runner.run(JOB, { 'node_id' => 7 }) } }

    assert_equal 1, @log.string.lines.size
    assert_includes @log.string, 'FailingTestJob: Failed for node 7: HTM::CircuitBreakerOpenError - open; temporary'
  end

  def test_a_permanent_failure_ends_the_job_and_is_logged_once
    @errors << HTM::ValidationError.new('too long')

    logged { assert_nil Runner.run(JOB, { 'node_id' => 7 }) }

    assert_equal 1, @log.string.lines.size
    assert_includes @log.string, 'not retried'
  end

  def test_run_returns_the_jobs_result
    assert_equal :done, Runner.run(JOB, {})
  end

  def test_the_first_wait_outlasts_the_breaker_and_each_is_longer
    waits = Array.new(Runner::RETRIES) { Runner.retry_wait(it, reset_timeout: 60) }

    assert_operator waits.first, :>, 60
    assert_equal waits.sort, waits
    assert_operator waits.sum, :>, 30 * 60
    assert_operator Runner.retry_wait(0, reset_timeout: 600), :>, 600
    assert_operator Runner.retry_wait(0, reset_timeout: 0), :>, 0
  end

  # ActiveJob

  def test_active_job_retries_a_temporary_failure_after_the_reset_time
    @errors << open_circuit
    enqueue(:test)

    logged { run_next }

    assert_equal 1, waiting.size
    assert_operator waiting.first['scheduled_at'] && Time.iso8601(waiting.first['scheduled_at']), :>, Time.now + RESET
    assert_equal [JOB, 7], [waiting.first['arguments'].first, waiting.first['arguments'].last['node_id']]
    run_next

    assert_empty waiting
    assert_equal [{ node_id: 7 }] * 2, @runs
  end

  def test_active_job_gives_up_after_the_last_retry_and_reports_the_error
    @errors.concat(Array.new(Runner::RETRIES + 1) { open_circuit })
    enqueue(:test)

    logged do
      Runner::RETRIES.times { run_next }
      assert_raises(HTM::CircuitBreakerOpenError) { run_next }
    end

    assert_empty waiting
    assert_equal Runner::RETRIES + 1, @runs.size
    assert_equal @runs.size, @log.string.lines.size, 'one line per attempt'
  end

  def test_active_job_does_not_retry_a_permanent_failure
    @errors << HTM::NotFoundError.new('gone')
    enqueue(:test)

    logged { run_next }

    assert_empty waiting
  end

  # The :inline adapter cannot run a job later and raises NotImplementedError
  def test_with_the_inline_adapter_enqueueing_does_not_raise
    @errors << open_circuit

    logged { enqueue(:inline) }

    assert_equal 1, @runs.size
    assert_includes @log.string, 'is not retried, inline cannot delay a job'
  end

  # Sidekiq is not in the bundle: these are the settings SidekiqRunner gives it

  def test_the_sidekiq_runner_retries_after_the_reset_time
    with_recording_sidekiq do |settings|
      runner = HTM::Jobs::SidekiqRunner

      assert_equal({ queue: :htm, retry: Runner::RETRIES }, settings[:options])
      assert_operator settings[:retry_in].call(0, open_circuit), :>, RESET
      assert_operator settings[:retry_in].call(1, open_circuit), :>, 2 * RESET
      @errors << open_circuit
      logged { assert_raises(HTM::CircuitBreakerOpenError) { runner.new.perform(JOB, { 'node_id' => 7 }) } }
    end
  end

  def test_sidekiq_kills_a_permanent_failure_and_records_the_one_it_gives_up_on
    with_recording_sidekiq do |settings|
      recorded = []
      args = { 'args' => [JOB, { 'node_id' => 7 }], 'retry_count' => Runner::RETRIES }
      HTM::StepFailures.stub(:record_job, ->(*given, **options) { recorded << [given.take(2), options] }) do
        settings[:exhausted].call(args, open_circuit)
      end

      assert_equal :kill, settings[:retry_in].call(0, HTM::Jobs::PermanentFailure.new('x'))
      assert_equal [[[HTM::Jobs::FailingTestJob, { node_id: 7 }], { attempts: Runner::RETRIES + 1 }]], recorded
    end
  end

  private

  def open_circuit = HTM::CircuitBreakerOpenError.new('open')

  def logged(&) = HTM.stub(:logger, Logger.new(@log), &)

  def enqueue(adapter)
    ActiveJob::Base.queue_adapter = adapter
    HTM::Jobs::ActiveJobRunner.perform_later(JOB, { 'node_id' => 7 })
  end

  # The jobs in the test adapter's queue, as they were serialized
  def waiting = ActiveJob::Base.queue_adapter.enqueued_jobs

  # Take the next job off the queue and run it as a worker does
  def run_next = ActiveJob::Base.execute(waiting.shift.select { |key, _value| key.is_a?(String) })

  # Runs the block with a `sidekiq` that records what a job class declares
  def with_recording_sidekiq
    settings = {}
    worker = Module.new do
      define_singleton_method(:included) do |job|
        job.define_singleton_method(:sidekiq_options) { |options| settings[:options] = options }
        job.define_singleton_method(:sidekiq_retry_in) { |&block| settings[:retry_in] = block }
        job.define_singleton_method(:sidekiq_retries_exhausted) { |&block| settings[:exhausted] = block }
      end
    end
    Dir.mktmpdir do |dir|
      FileUtils.touch(File.join(dir, 'sidekiq.rb'))
      $LOAD_PATH.unshift(dir)
      Object.const_set(:Sidekiq, Module.new { const_set(:Worker, worker) })
      yield settings.tap { load File.expand_path('../lib/htm/jobs/sidekiq_runner.rb', __dir__) }
    ensure
      forget_sidekiq(dir)
    end
  end

  def forget_sidekiq(dir)
    $LOAD_PATH.delete(dir)
    $LOADED_FEATURES.reject! { it.end_with?('/sidekiq.rb') && it.include?(File.basename(dir)) }
    Object.send(:remove_const, :Sidekiq)
    HTM::Jobs.send(:remove_const, :SidekiqRunner)
    HTM::Jobs.autoload(:SidekiqRunner, File.expand_path('../lib/htm/jobs/sidekiq_runner', __dir__))
  end
end
