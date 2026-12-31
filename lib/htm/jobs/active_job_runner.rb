# frozen_string_literal: true

require 'active_job'
require_relative 'runner'

class HTM
  module Jobs
    # The ActiveJob class every HTM job is enqueued through (job backend
    # :active_job); see Runner. It retries what Runner raises, a temporary
    # failure; after the last try the error goes on to the queue adapter,
    # which records a failed job. So does a permanent failure when
    # job.permanent_failures is :fail, without a retry.
    #
    # @example
    #   HTM::Jobs::ActiveJobRunner.perform_later("HTM::Jobs::GenerateEmbeddingJob", { "node_id" => 42 })
    #
    class ActiveJobRunner < ActiveJob::Base
      queue_as Runner::QUEUE

      # ActiveJob counts the first run as an attempt, and passes the runs so far
      retry_on StandardError, attempts: Runner::RETRIES + 1, wait: ->(executions) { Runner.retry_wait(executions - 1) }

      # Declared after retry_on, so it is tried first: not retried, and on to
      # the queue adapter
      rescue_from(PermanentFailure) { |error| raise error }

      # With Sidekiq as the queue adapter, Sidekiq would add its own 25
      # retries once ActiveJob gives up. Zero sends the job to its dead set.
      sidekiq_options retry: 0 if respond_to?(:sidekiq_options)

      # @param job_name [String] the HTM job's class name
      # @param params [Hash] its arguments
      def perform(job_name, params) = Runner.run(job_name, params, attempt: executions)

      # Queue the job again. An adapter that cannot run a job later (:inline)
      # raises NotImplementedError; the job then ends, as with HTM's own
      # :inline backend, and the code that enqueued it goes on.
      def retry_job(options = {})
        super
      rescue NotImplementedError
        HTM.logger.warn "ActiveJobRunner: #{arguments.first} is not retried, #{self.class.queue_adapter_name} cannot delay a job"
        record_last_run(options[:error])
      end

      private

      # Records the failure of a job that was to be retried and cannot be
      def record_last_run(error)
        return unless error

        job_name, params = arguments
        HTM::StepFailures.record_job(Runner.job_class(job_name), params.transform_keys(&:to_sym), error, attempts: executions)
      end
    end
  end
end
