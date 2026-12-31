# frozen_string_literal: true

require_relative 'test_helper'
require 'active_job'
require 'open3'

# HTM::Jobs::Runner and the named classes the :active_job and :sidekiq
# backends enqueue through
class JobRunnerTest < Minitest::Test
  Runner = HTM::Jobs::Runner

  # An HTM job (named HTM::Jobs::RecordingTestJob by setup) that records
  # what perform received
  def setup
    skip_without_database
    calls = @calls = []
    job = Module.new { define_singleton_method(:perform) { |**params| calls << params } }
    HTM::Jobs.const_set(:RecordingTestJob, job)
  end

  def teardown
    HTM::Jobs.send(:remove_const, :RecordingTestJob) if @calls
  end

  def test_payload_is_the_class_name_and_string_keyed_params
    assert_equal ['HTM::Jobs::GenerateEmbeddingJob', { 'node_id' => 7 }],
                 Runner.payload(HTM::Jobs::GenerateEmbeddingJob, { node_id: 7 })
  end

  def test_run_calls_perform_with_symbol_keys
    Runner.run('HTM::Jobs::RecordingTestJob', { 'node_id' => 7, 'robot_id' => 2 })

    assert_equal [{ node_id: 7, robot_id: 2 }], @calls
  end

  # A worker process creates no HTM instance, so nothing has loaded the models
  def test_run_connects_a_process_that_only_runs_jobs
    script = <<~RUBY
      require 'htm'
      HTM.config.logger = Logger.new($stdout)
      4.times.map { Thread.new { HTM::Jobs::Runner.run('GenerateTagsJob', { 'node_id' => 0 }) } }.each(&:join)
    RUBY
    output, status = Open3.capture2e(RbConfig.ruby, '-I', File.expand_path('../lib', __dir__), '-e', script)

    assert_predicate status, :success?, output
    assert_equal 4, output.scan('GenerateTagsJob: Node 0 not found').size, output
  end

  def test_job_class_accepts_only_htm_jobs
    assert_equal HTM::Jobs::GenerateTagsJob, Runner.job_class('HTM::Jobs::GenerateTagsJob')
    assert_equal HTM::Jobs::GenerateTagsJob, Runner.job_class('GenerateTagsJob')
    ['Kernel', 'File', 'HTM::Jobs::NodeLookup', 'HTM::Jobs::MissingJob', 'Object::Kernel', ''].each do |name|
      assert_raises(HTM::Error, name) { Runner.job_class(name) }
    end
  end

  # A worker finds the runner by name, as ActiveJob does when it runs a job
  def test_active_job_round_trip_runs_the_htm_job
    ActiveJob::Base.queue_adapter = :inline
    ActiveJob::Base.logger = Logger.new(IO::NULL)

    with_backend(:active_job) { HTM::JobAdapter.enqueue(HTM::Jobs::RecordingTestJob, node_id: 7) }

    assert_equal [{ node_id: 7 }], @calls
    assert_equal 'htm', HTM::Jobs::ActiveJobRunner.queue_name
  end

  def test_sidekiq_backend_enqueues_the_runner_payload
    enqueued = []
    runner = Class.new { define_singleton_method(:perform_async) { |*args| enqueued << args } }
    with_constant(Object, :Sidekiq, Module.new) do
      with_constant(HTM::Jobs, :SidekiqRunner, runner) do
        with_backend(:sidekiq) { HTM::JobAdapter.enqueue(HTM::Jobs::RecordingTestJob, node_id: 7) }
      end
    end

    assert_equal [['HTM::Jobs::RecordingTestJob', { 'node_id' => 7 }]], enqueued
  end

  private

  def with_backend(backend)
    saved = HTM.configuration.job.backend
    HTM.configuration.job.backend = backend
    yield
  ensure
    HTM.configuration.job.backend = saved
  end

  # Runs the block with +owner+::+name+ set to +value+, then restores it
  # (an autoload included)
  def with_constant(owner, name, value)
    autoload_path = owner.autoload?(name)
    saved = owner.const_get(name) if !autoload_path && owner.const_defined?(name, false)
    owner.send(:remove_const, name) if owner.const_defined?(name, false) && !autoload_path
    owner.const_set(name, value)
    yield
  ensure
    owner.send(:remove_const, name)
    owner.const_set(name, saved) if saved
    owner.autoload(name, autoload_path) if autoload_path
  end
end
