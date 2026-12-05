# frozen_string_literal: true

require 'sidekiq'
require_relative 'runner'

class HTM
  module Jobs
    # The Sidekiq job every HTM job is enqueued through (job backend
    # :sidekiq); see Runner. Sidekiq arguments must be JSON, so params
    # travel with String keys.
    #
    # @example
    #   HTM::Jobs::SidekiqRunner.perform_async("HTM::Jobs::GenerateEmbeddingJob", { "node_id" => 42 })
    #
    class SidekiqRunner
      include Sidekiq::Worker

      sidekiq_options queue: Runner::QUEUE, retry: 3

      # @param job_name [String] the HTM job's class name
      # @param params [Hash] its arguments
      def perform(job_name, params) = Runner.run(job_name, params)
    end
  end
end
