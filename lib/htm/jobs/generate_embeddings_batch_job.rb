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
    #
    class GenerateEmbeddingsBatchJob
      extend NodeBatch
      singleton_class.prepend NodeScope

      # Most texts in one request; a longer list makes more requests
      BATCH_SIZE = 64

      # @param node_ids [Array<Integer>] IDs of the nodes to embed; nodes
      #   that have an embedding are left alone
      #
      def self.perform(node_ids:)
        nodes = active_nodes(node_ids).reject(&:embedding)
        in_batches(nodes, size: BATCH_SIZE, single: GenerateEmbeddingJob) { |batch| embed(batch) }
      end

      class << self
        private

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
