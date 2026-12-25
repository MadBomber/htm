# frozen_string_literal: true

require_relative '../errors'
require_relative '../embedding_service'
require_relative '../near_duplicate'

require_relative 'node_lookup'
require_relative 'node_scope'
require_relative 'failure_logging'
require_relative 'llm_call_timer'

class HTM
  module Jobs
    # Background job to generate and store vector embeddings for nodes
    #
    # @see ADR-016: Async Embedding and Tag Generation
    #
    class GenerateEmbeddingJob
      extend NodeLookup
      singleton_class.prepend NodeScope
      extend FailureLogging

      # Generate embedding for a node
      #
      # @param node_id [Integer] ID of the node to process
      #
      def self.perform(node_id:)
        node = find_node(node_id) or return
        return if node.embedding

        timer = LlmCallTimer.start(job: 'embedding', latency: :embedding_latency,
                                   provider: HTM.configuration.embedding_provider)
        begin
          embed(node, timer)
        rescue HTM::CircuitBreakerOpenError
          timer.circuit_open
          log_circuit_open(node_id)
        rescue StandardError => e
          timer.error
          log_failure(node_id, e, known: { HTM::EmbeddingError => 'Embedding failed' })
        end
      end

      class << self
        # Store a node's embedding, merge the node with a near duplicate when
        # dedup.enabled (HTM::NearDuplicate), then queue relationships for
        # the node that is left: its nearest neighbors can be found now
        #
        # @param node [HTM::Models::Node]
        # @param result [Hash] see HTM::EmbeddingService.generate
        # @yield once the embedding is stored
        # @return [void]
        #
        def store(node, result)
          dimension = result[:dimension]
          node_id = node.id
          node.update(embedding: result[:storage_embedding], embedding_dimension: dimension)
          yield if block_given?
          HTM.logger.info "GenerateEmbeddingJob: Generated embedding for node #{node_id} (#{dimension} dimensions)"

          HTM::JobAdapter.enqueue(HTM::Jobs::GenerateRelationshipsJob, node_id: surviving_id(node_id))
        end

        private

        # Generate and store the node's embedding, and record success
        def embed(node, timer)
          store(node, HTM::EmbeddingService.generate(node.content)) { timer.success }
        end

        # The node to relate after the write-time merge: the node itself,
        # or the node it was folded into
        #
        # @param node_id [Integer]
        # @return [Integer]
        def surviving_id(node_id) = HTM::NearDuplicate.merge_safely(node_id)&.fetch(:kept) || node_id
      end
    end
  end
end
