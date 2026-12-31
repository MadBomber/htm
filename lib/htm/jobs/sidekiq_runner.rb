# frozen_string_literal: true

require 'sidekiq'
require_relative 'runner'

class HTM
  module Jobs
    # The Sidekiq job every HTM job is enqueued through (job backend
    # :sidekiq); see Runner. Sidekiq arguments must be JSON, so params
    # travel with String keys. Sidekiq retries what Runner raises, a temporary
    # failure, and moves the job to its dead set after the last try. A
    # permanent failure goes there at once when job.permanent_failures is :fail.
    #
    # @example
    #   HTM::Jobs::SidekiqRunner.perform_async("HTM::Jobs::GenerateEmbeddingJob", { "node_id" => 42 })
    #
    class SidekiqRunner
      include Sidekiq::Worker

      sidekiq_options queue: Runner::QUEUE, retry: Runner::RETRIES

      # Sidekiq passes 0 for the first retry
      sidekiq_retry_in { |retried, error| error.is_a?(PermanentFailure) ? :kill : Runner.retry_wait(retried) }

      # Only Sidekiq knows that a temporary failure was the last
      sidekiq_retries_exhausted { |job, error| SidekiqRunner.record_exhausted(job, error) }

      # Records the failure of a job Sidekiq gives up on
      #
      # @param job [Hash] Sidekiq's job: "args" and "retry_count" (from 0)
      # @param error [StandardError]
      # @return [Integer] records written
      def self.record_exhausted(job, error)
        job_name, params = job['args']
        HTM::StepFailures.record_job(Runner.job_class(job_name), params.transform_keys(&:to_sym), error,
                                     attempts: job['retry_count'].to_i + 1)
      end

      # @param job_name [String] the HTM job's class name
      # @param params [Hash] its arguments
      def perform(job_name, params) = Runner.run(job_name, params)
    end
  end
end
