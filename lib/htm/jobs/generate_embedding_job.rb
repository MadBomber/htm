# frozen_string_literal: true

require_relative '../errors'
require_relative '../embedding_service'
require_relative '../near_duplicate'
require_relative '../step_failures'

require_relative 'node_lookup'
require_relative 'node_scope'
require_relative 'llm_call_timer'

class HTM
  module Jobs
    # Background job to generate and store vector embeddings for nodes
    #
    # @see ADR-016: Async Embedding and Tag Generation
    #
    class GenerateEmbeddingJob
      extend NodeLookup
      extend NodeScope

      # The step a failure is recorded under (HTM::StepFailures)
      STEP = :embedding

      # Generate embedding for a node. A node that has one is not embedded
      # again; what an earlier run left undone after storing it is done.
      #
      # @param node_id [Integer] ID of the node to process
      # @raise [StandardError] whatever fails (see HTM::Jobs::Failure)
      #
      def self.perform(node_id:)
        in_scope_of(node_id) { embed(node_id).tap { HTM::StepFailures.succeeded(node_id, STEP) } }
      end

      class << self
        # Store a node's embedding, then do what waits for it (see .follow_up)
        #
        # @param node [HTM::Models::Node]
        # @param result [Hash] see HTM::EmbeddingService.generate
        # @return [void]
        #
        def store(node, result)
          save(node, result)
          follow_up(node.id)
        end

        # Do what waits for the embeddings of +nodes+ (see .follow_up) where
        # it was not done, because the job that stored them ended before it
        # could. A node with relationships is taken to have had it.
        #
        # @param nodes [Array<HTM::Models::Node>] nodes with an embedding
        # @return [void]
        #
        def resume(nodes)
          ids = nodes.map(&:id)
          HTM::StepFailures.succeeded(ids, STEP)
          (ids - HTM::Models::NodeRelationship.where(source_id: ids).distinct.select_map(:source_id)).each { follow_up(it) }
        end

        private

        # Embed the node unless it has an embedding, then do what waits for it
        def embed(node_id)
          node = find_node(node_id) or return
          return follow_up(node_id) if node.embedding

          timer = LlmCallTimer.start(job: 'embedding', latency: :embedding_latency,
                                     provider: HTM.configuration.embedding_provider)
          timer.measure { save(node, HTM::EmbeddingService.generate(node.content)) }
          follow_up(node.id)
        end

        # Store the node's embedding
        def save(node, result)
          dimension = result[:dimension]
          node.update(embedding: result[:storage_embedding], embedding_dimension: dimension)
          HTM.logger.info "GenerateEmbeddingJob: Generated embedding for node #{node.id} (#{dimension} dimensions)"
        end

        # Merge the node with a near duplicate when dedup.enabled
        # (HTM::NearDuplicate), then queue relationships for the node that is
        # left: its nearest neighbors can be found now
        def follow_up(node_id)
          HTM::JobAdapter.enqueue(HTM::Jobs::GenerateRelationshipsJob, node_id: surviving_id(node_id))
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
