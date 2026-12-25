# frozen_string_literal: true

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
    module Runner
      # Queue for HTM's jobs in ActiveJob and Sidekiq
      QUEUE = :htm

      # A job class name under HTM::Jobs
      JOB_NAME = /\A[A-Z]\w*Job\z/

      module_function

      # The queue payload for +job_class+ and +params+
      #
      # @param job_class [Class] an HTM::Jobs class
      # @param params [Hash] keyword arguments for its perform
      # @return [Array(String, Hash)] the class name and String-keyed params
      def payload(job_class, params) = [job_class.name, params.transform_keys(&:to_s)]

      # Run the job a payload names
      #
      # @param job_name [String] e.g. "HTM::Jobs::GenerateEmbeddingJob"
      # @param params [Hash] its arguments, String or Symbol keys
      # @return [Object] the job's result
      # @raise [HTM::Error] when +job_name+ is not an HTM job
      def run(job_name, params)
        job_class(job_name).perform(**params.transform_keys(&:to_sym))
      ensure
        HTM::QueryCache.expire_searches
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
