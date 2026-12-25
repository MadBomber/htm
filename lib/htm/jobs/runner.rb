# frozen_string_literal: true

require_relative 'failure'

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
    # the job ends.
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
      # @return [Object, nil] the job's result; nil after a permanent failure
      # @raise [HTM::Error] when +job_name+ is not an HTM job
      # @raise [StandardError] a temporary failure of the job
      def run(job_name, params)
        attempt(job_class(job_name), params.transform_keys(&:to_sym))
      ensure
        HTM::QueryCache.expire_searches
      end

      # Perform +job+, logging a failure and raising it when it is temporary
      #
      # @param job [Class] an HTM::Jobs class
      # @param params [Hash] keyword arguments for its perform
      # @return [Object, nil]
      def attempt(job, params)
        connect!
        job.public_send(ENTRY_POINTS[job.name], **params)
      rescue StandardError => e
        temporary = Failure.temporary?(e)
        Failure.log(job, params, e, note: temporary ? 'temporary, left to the queue to retry' : 'not retried')
        raise if temporary
      end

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
