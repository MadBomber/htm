# frozen_string_literal: true

require 'async'
require 'async/barrier'
require_relative 'query_cache'
require_relative 'jobs/runner'
require_relative 'jobs/failure'
require_relative 'step_failures'

class HTM
  # Job adapter for pluggable background job backends
  #
  # Supports multiple job backends to work seamlessly across different
  # application types (CLI, Sinatra, Rails).
  #
  # Supported backends:
  # - :active_job - Rails ActiveJob (recommended for Rails apps)
  # - :sidekiq - Direct Sidekiq integration (recommended for Sinatra apps)
  # - :inline - Synchronous execution (recommended for CLI and tests)
  # - :thread - Background thread (legacy, for standalone apps)
  # - :fiber - Fiber-based concurrency using async gem (recommended for I/O-bound jobs)
  #
  # @example Configure job backend
  #   HTM.configure do |config|
  #     config.job.backend = :active_job
  #   end
  #
  # @example Enqueue a job
  #   HTM::JobAdapter.enqueue(HTM::Jobs::GenerateEmbeddingJob, node_id: 123)
  #
  # @see ADR-016: Async Embedding and Tag Generation
  #
  module JobAdapter
    # One job to run: the job class and the keyword arguments for its perform
    Job = Data.define(:job_class, :params) do
      # @return [String] the job class name
      def name = job_class.name

      # Run the job now, logging and recording (HTM::StepFailures), not
      # raising, any failure: these backends have no queue that could run it
      # again. Searches cached
      # before it do not have what it stored, so they are not used again.
      #
      # @param label [String] how the job was run, for the log ("Inline", "Fiber", ...)
      # @return [Object, nil] the job's result; nil when it failed
      #
      def run(label)
        job_class.perform(**params)
      rescue StandardError => e
        HTM::Jobs::Failure.log(job_class, params, e, note: "#{label} jobs are not retried")
        HTM::StepFailures.record_job(job_class, params, e)
        nil
      ensure
        HTM::QueryCache.expire_searches
      end
    end

    # Backend name => method that enqueues one Job with it
    BACKENDS = {
      active_job: :enqueue_active_job,
      sidekiq: :enqueue_sidekiq,
      inline: :enqueue_inline,
      thread: :enqueue_thread,
      fiber: :enqueue_fiber
    }.freeze

    class << self
      # Enqueue a background job using the configured backend
      #
      # @param job_class [Class] Job class to enqueue (must respond to :perform)
      # @param params [Hash] Parameters to pass to the job
      # @return [void]
      #
      # @raise [HTM::Error] If job backend is unknown
      #
      def enqueue(job_class, **params)
        dispatch(Job.new(job_class:, params:), HTM.configuration.job_backend)
      end

      # Execute multiple jobs in parallel using fibers
      # Best for I/O-bound jobs like LLM API calls
      #
      # @param jobs [Array<Array>] Array of [job_class, params] pairs
      # @return [void]
      #
      # @example Run embedding and tags jobs in parallel
      #   JobAdapter.enqueue_parallel([
      #     [GenerateEmbeddingJob, { node_id: 123 }],
      #     [GenerateTagsJob, { node_id: 123 }]
      #   ])
      #
      def enqueue_parallel(jobs)
        return if jobs.empty?

        pending = jobs.map { |job_class, params| Job.new(job_class:, params:) }
        backend = HTM.configuration.job_backend
        return enqueue_parallel_fiber(pending) if backend == :fiber

        # Inline runs them one after another; other backends enqueue each job separately
        pending.each { dispatch(it, backend) }
      end

      private

      # Enqueue a job with the named backend
      #
      # @raise [HTM::Error] If the backend is unknown
      def dispatch(job, backend)
        method_name = BACKENDS.fetch(backend) do
          raise HTM::Error, "Unknown job backend: #{backend}. Supported backends: :active_job, :sidekiq, :inline, :thread, :fiber"
        end
        send(method_name, job)
      rescue HTM::Jobs::PermanentFailure => e
        # An adapter that runs the job as it is enqueued (ActiveJob's :inline)
        # hands its failure, logged and recorded by now, to the enqueuer,
        # which has other jobs to enqueue
        HTM.logger.warn "#{job.name}: failed for good as it was enqueued: #{e.message}"
      end

      # Enqueue job using ActiveJob (Rails)
      def enqueue_active_job(job)
        unless defined?(ActiveJob)
          raise HTM::Error, "ActiveJob is not available. Add 'activejob' gem or use a different backend."
        end

        HTM::Jobs::ActiveJobRunner.perform_later(*HTM::Jobs::Runner.payload(job.job_class, job.params))
      end

      # Enqueue job using Sidekiq directly
      def enqueue_sidekiq(job)
        unless defined?(Sidekiq)
          raise HTM::Error, "Sidekiq is not available. Add 'sidekiq' gem or use a different backend."
        end

        HTM::Jobs::SidekiqRunner.perform_async(*HTM::Jobs::Runner.payload(job.job_class, job.params))
      end

      # Execute job inline (synchronously)
      def enqueue_inline(job) = job.run('Inline')

      # Execute job in background thread (legacy)
      def enqueue_thread(job)
        Thread.new { job.run('Thread') }
      rescue StandardError => e
        HTM.logger.error "Failed to start thread for #{job.name}: #{e.message}"
      end

      # Execute job using async gem (fiber-based concurrency)
      # Non-blocking for I/O-bound operations like LLM API calls
      def enqueue_fiber(job)
        Async { job.run('Fiber') }
      rescue StandardError => e
        HTM.logger.error "Failed to start fiber for #{job.name}: #{e.message}"
      end

      # Execute multiple jobs in parallel using async fibers
      def enqueue_parallel_fiber(jobs)
        Async do
          barrier = Async::Barrier.new
          jobs.each { start_in(barrier, it) }
          barrier.wait
        end
      rescue StandardError => e
        HTM.logger.error "Failed to start parallel fibers: #{e.message}"
      end

      # Start one job as a fiber under the barrier
      def start_in(barrier, job)
        barrier.async { job.run('Parallel fiber') }
      end
    end
  end
end
