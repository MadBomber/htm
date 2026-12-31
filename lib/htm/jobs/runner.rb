# frozen_string_literal: true

require_relative 'failure'
require_relative '../step_failures'

class HTM
  # HTM's background jobs (embeddings, tags, propositions, relationships)
  module Jobs
    # Autoloaded so a worker resolves "HTM::Jobs::ActiveJobRunner" or
    # "HTM::Jobs::SidekiqRunner" by name even if it never enqueued a job
    autoload :ActiveJobRunner, File.expand_path('active_job_runner', __dir__)
    autoload :SidekiqRunner, File.expand_path('sidekiq_runner', __dir__)

    # Runs an HTM job named in a queue payload. ActiveJob and Sidekiq store a
    # job as its class name plus JSON arguments; ActiveJobRunner and
    # SidekiqRunner (named constants a worker process can load) hand both to
    # Runner, which turns them back into a call to the job's perform.
    #
    # Runner decides what the queue sees: a temporary failure
    # (HTM::Jobs::Failure) is raised, so the queue runs the job again after
    # Runner.retry_wait, at most RETRIES times. A permanent one is logged and
    # the job ends, or raised as PermanentFailure, which is not retried, when
    # job.permanent_failures is :fail. A failure that will not be retried is
    # recorded (HTM::StepFailures).
    module Runner
      # Queue for HTM's jobs in ActiveJob and Sidekiq
      QUEUE = :htm

      # Times a job is run again after a temporary failure
      RETRIES = 5

      # The method that runs a job from a queue, which may run a finished job
      # again (see GenerateTagsJob.perform_once)
      ENTRY_POINTS = Hash.new(:perform).merge('HTM::Jobs::GenerateTagsJob' => :perform_once).freeze

      # Held while the first job of a worker process loads the models
      CONNECTING = Mutex.new

      # A job class name under HTM::Jobs
      JOB_NAME = /\A[A-Z]\w*Job\z/

      module_function

      # The queue payload for +job_class+ and +params+
      #
      # @param job_class [Class] an HTM::Jobs class
      # @param params [Hash] keyword arguments for its perform
      # @return [Array(String, Hash)] the class name and String-keyed params
      def payload(job_class, params) = [job_class.name, params.transform_keys(&:to_s)]

      # Run the job a payload names, logging any failure once
      #
      # @param job_name [String] e.g. "HTM::Jobs::GenerateEmbeddingJob"
      # @param params [Hash] its arguments, String or Symbol keys
      # @param attempt [Integer, nil] this run's number, from 1; nil when the
      #   caller does not count, and then records a last temporary failure itself
      # @return [Object, nil] the job's result; nil after a permanent failure
      # @raise [HTM::Error] when +job_name+ is not an HTM job
      # @raise [StandardError] a temporary failure of the job, or
      #   PermanentFailure when job.permanent_failures is :fail
      def run(job_name, params, attempt: nil)
        attempt(job_class(job_name), params.transform_keys(&:to_sym), number: attempt)
      ensure
        HTM::QueryCache.expire_searches
      end

      # Perform +job+, logging a failure and raising it when it is temporary
      #
      # @param job [Class] an HTM::Jobs class
      # @param params [Hash] keyword arguments for its perform
      # @param number [Integer, nil] see .run
      # @return [Object, nil]
      def attempt(job, params, number: nil)
        connect!
        job.public_send(ENTRY_POINTS[job.name], **params)
      rescue StandardError => e
        failed(job, params, e, number:)
      end

      # Logs a failed run, records it when the job will not run again, and
      # decides what the queue sees of it
      #
      # @raise [StandardError] +error+ when temporary; see Failure.give_up
      def failed(job, params, error, number: nil)
        temporary = Failure.temporary?(error)
        Failure.log(job, params, error, note: temporary ? 'temporary, left to the queue to retry' : 'not retried')
        HTM::StepFailures.record_job(job, params, error, attempts: number || 1) if !temporary || last_try?(number)
        raise error if temporary

        Failure.give_up(error)
      end

      # @param number [Integer, nil] a run's number, from 1
      # @return [Boolean] whether the queue will not run the job again
      def last_try?(number) = !number.nil? && number > RETRIES

      # Connect to the database and load the models. A worker process may
      # have done neither: it creates no HTM instance.
      #
      # @return [void]
      # @raise [Sequel::DatabaseConnectionError]
      def connect!
        CONNECTING.synchronize do
          HTM.db
          HTM::SequelConfig.ensure_models_loaded!
        end
      end

      # Seconds to wait before running a failed job again. Even the first wait
      # is longer than the circuit breaker's reset time, so a job refused by
      # an open breaker is not refused by the same opening again. It doubles
      # each time: by default 65 seconds, then about 2, 4, 9 and 17 minutes.
      # Up to a tenth is added at random, so the jobs an outage stopped do not
      # all come back at once.
      #
      # @param retried [Integer] how often the job was run again already
      # @param reset_timeout [Numeric] circuit_breaker.reset_timeout, seconds
      # @param margin [Numeric] seconds waited on top of it
      # @return [Integer]
      def retry_wait(retried, reset_timeout: HTM.configuration.circuit_breaker_reset_timeout, margin: 5)
        wait = (reset_timeout + margin) * (2**retried)
        (wait * (1 + (rand * 0.1))).ceil
      end

      # The HTM::Jobs class +job_name+ names; nothing outside HTM::Jobs, so a
      # queue payload cannot name an arbitrary class
      #
      # @param job_name [String]
      # @return [Class]
      # @raise [HTM::Error] when +job_name+ is not an HTM job
      def job_class(job_name)
        short = job_name.to_s.delete_prefix('HTM::Jobs::')
        raise HTM::Error, "Not an HTM job: #{job_name.inspect}" unless short.match?(JOB_NAME) && Jobs.const_defined?(short, false)

        Jobs.const_get(short, false)
      end
    end
  end
end
