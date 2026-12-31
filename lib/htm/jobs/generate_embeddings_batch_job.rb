# frozen_string_literal: true

require_relative '../embedding_service'
require_relative 'generate_embedding_job'
require_relative 'node_batch'
require_relative 'node_scope'
require_relative 'llm_call_timer'

class HTM
  module Jobs
    # Background job that embeds several nodes with one request to the
    # embedding provider: the propositions of one source.
    #
    # When a request gives no usable vectors, its nodes are embedded one at a
    # time by GenerateEmbeddingJob, so one bad text costs only itself.
    # Run again, the job embeds only the nodes that have no embedding yet.
    #
    class GenerateEmbeddingsBatchJob
      extend NodeBatch
      extend NodeScope

      # Most texts in one request; a longer list makes more requests
      BATCH_SIZE = 64

      # The step a failure is recorded under (HTM::StepFailures)
      STEP = :embedding

      # @param node_ids [Array<Integer>] IDs of the nodes to embed; nodes
      #   that have an embedding are not embedded again
      # @raise [StandardError] the first temporary failure, after all nodes were tried (see NodeBatch)
      #
      def self.perform(node_ids:) = in_scopes_of(node_ids) { work_on(it) }

      class << self
        private

        # Work on the nodes of one namespace
        def work_on(node_ids)
          embedded, pending = active_nodes(node_ids).partition(&:embedding)
          GenerateEmbeddingJob.resume(embedded)
          in_batches(pending, size: BATCH_SIZE, single: GenerateEmbeddingJob) { |batch| embed(batch) }
        end

        # Embed all +nodes+ in one request and store each its own vector
        def embed(nodes)
          timer = LlmCallTimer.start(job: 'embedding', latency: :embedding_latency, provider: HTM.configuration.embedding_provider)
          results = timer.measure { HTM::EmbeddingService.generate_batch(nodes.map(&:content)) }
          nodes.zip(results) { |node, result| GenerateEmbeddingJob.store(node, result) }
        end
      end
    end
  end
end
