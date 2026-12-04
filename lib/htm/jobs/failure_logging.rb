# frozen_string_literal: true

class HTM
  module Jobs
    # Failure logging shared by the background jobs
    #
    # @example
    #   class GenerateTagsJob
    #     extend HTM::Jobs::FailureLogging
    #   end
    #
    module FailureLogging
      private

      # Log a job failure for a node under the job's name
      #
      # @param node_id [Integer]
      # @param error [StandardError]
      # @param known [Hash{Class => String}] labels for expected error classes;
      #   any other error is logged as unexpected, with its class name
      # @return [void]
      #
      def log_failure(node_id, error, known: {})
        HTM.logger.error "#{job_name}: #{failure_message(node_id, error, known)}"
      end

      # Log that the circuit breaker refused the job's LLM call
      #
      # @param node_id [Integer]
      # @return [void]
      #
      def log_circuit_open(node_id)
        HTM.logger.warn "#{job_name}: Circuit breaker open for node #{node_id}"
      end

      # @return [String] the job class name without its namespace
      def job_name = name.split('::').last

      # @return [String] the failure description, without the job name
      def failure_message(node_id, error, known)
        message = error.message
        label = known.find { |klass, _| error.is_a?(klass) }&.last
        return "#{label} for node #{node_id}: #{message}" if label

        "Unexpected error for node #{node_id}: #{error.class.name} - #{message}"
      end
    end
  end
end
