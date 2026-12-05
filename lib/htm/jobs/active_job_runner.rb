# frozen_string_literal: true

require 'active_job'
require_relative 'runner'

class HTM
  module Jobs
    # The ActiveJob class every HTM job is enqueued through (job backend
    # :active_job); see Runner
    #
    # @example
    #   HTM::Jobs::ActiveJobRunner.perform_later("HTM::Jobs::GenerateEmbeddingJob", { "node_id" => 42 })
    #
    class ActiveJobRunner < ActiveJob::Base
      queue_as Runner::QUEUE

      # @param job_name [String] the HTM job's class name
      # @param params [Hash] its arguments
      def perform(job_name, params) = Runner.run(job_name, params)
    end
  end
end
