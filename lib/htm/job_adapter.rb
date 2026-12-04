# frozen_string_literal: true

require 'async'
require 'async/barrier'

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

      # Run the job now, logging (not raising) any failure
      #
      # @param label [String] how the job was run, for the log ("Inline", "Fiber", ...)
      # @return [Object] the job's result
      #
      def run(label)
        job_class.perform(**params)
      rescue StandardError => e
        HTM.logger.error "#{label} job #{name} failed: #{e.class.name} - #{e.message}"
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
      end

      # Enqueue job using ActiveJob (Rails)
      def enqueue_active_job(job)
        unless defined?(ActiveJob)
          raise HTM::Error, "ActiveJob is not available. Add 'activejob' gem or use a different backend."
        end

        # Convert job class to ActiveJob if needed
        active_job_class = to_active_job_class(job.job_class)
        active_job_class.perform_later(**job.params)
      end

      # Enqueue job using Sidekiq directly
      def enqueue_sidekiq(job)
        unless defined?(Sidekiq)
          raise HTM::Error, "Sidekiq is not available. Add 'sidekiq' gem or use a different backend."
        end

        # Convert job class to Sidekiq worker if needed
        sidekiq_class = to_sidekiq_worker(job.job_class)

        # Sidekiq 7.x requires native JSON types - convert symbol keys to strings
        sidekiq_class.perform_async(job.params.transform_keys(&:to_s))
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

      # Convert HTM job class to ActiveJob class
      def to_active_job_class(job_class)
        # If it's already an ActiveJob, return it
        return job_class if job_class < ActiveJob::Base

        # Create wrapper ActiveJob class
        Class.new(ActiveJob::Base) do
          queue_as :htm

          define_method(:perform) do |**params|
            job_class.perform(**params)
          end

          # Set descriptive name
          define_singleton_method(:name) do
            "#{job_class.name}ActiveJobWrapper"
          end
        end
      end

      # Convert HTM job class to Sidekiq worker
      def to_sidekiq_worker(job_class)
        # If it's already a Sidekiq worker, return it
        return job_class if job_class.included_modules.include?(Sidekiq::Worker)

        # Create wrapper Sidekiq worker
        # Note: Sidekiq 7.x requires JSON-compatible args, so we accept a hash
        # and convert string keys back to symbols for the underlying job
        Class.new do
          include Sidekiq::Worker

          sidekiq_options queue: :htm, retry: 3

          define_method(:perform) do |params|
            # Convert string keys back to symbols for the job class
            symbolized_params = params.transform_keys(&:to_sym)
            job_class.perform(**symbolized_params)
          end

          # Set descriptive name
          define_singleton_method(:name) do
            "#{job_class.name}SidekiqWrapper"
          end
        end
      end
    end
  end
end
