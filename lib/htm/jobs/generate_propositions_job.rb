# frozen_string_literal: true

require_relative '../errors'
require_relative '../proposition_service'
require_relative '../proposition_context'
require_relative '../entity_propagation'

require_relative 'node_lookup'
require_relative 'failure_logging'

class HTM
  module Jobs
    # Background job to extract propositions from nodes and create new nodes
    #
    # @see PropositionService
    #
    class GeneratePropositionsJob
      extend NodeLookup
      extend FailureLogging

      # Generate propositions for a node
      #
      # @param node_id [Integer] ID of the node to process
      # @param robot_id [Integer] ID of the robot that owns this node
      #
      def self.perform(node_id:, robot_id:)
        node = find_node(node_id) or return
        return if made_by_this_job?(node)

        begin
          propose(node, robot_id)
        rescue HTM::CircuitBreakerOpenError
          log_circuit_open(node_id)
        rescue StandardError => e
          log_failure(node_id, e, known: { HTM::PropositionError => 'Proposition extraction failed',
                                           Sequel::ValidationFailed => 'Database validation failed' })
        end
      end

      class << self
        # True for a proposition this job stored (it carries a derived_from
        # link made by the job), so propositions never yield propositions.
        # File chunks and other extracted nodes do get them.
        #
        # @param node [HTM::Models::Node]
        # @return [Boolean]
        def made_by_this_job?(node) = node.extracted_proposition?

        # Store +text+ as a proposition of +source+, linked derived_from it.
        # Text already stored (an earlier extraction, or another node) is
        # skipped, except a proposition soft-deleted with its old chunk,
        # which is revived and linked to +source+. Each proposition takes the
        # source's event time, unless it states its own (read relative to
        # when the source was recorded).
        #
        # @param text [String]
        # @param source [HTM::Models::Node]
        # @param robot_id [Integer]
        # @param speaker [String, nil] who said it; stored as metadata.speaker
        #   of a new proposition node
        # @yieldparam node [HTM::Models::Node] a new proposition node, to enrich
        # @return [HTM::Models::Node, nil] the node created or revived; nil
        #   when the text was already stored
        #
        def store_proposition(text, source:, robot_id:, speaker: nil)
          existing = stored_proposition(text)
          return (existing if revived?(existing, source.id)) if existing

          HTM::Models::Node.create_proposition(text, source:, robot_id:, speaker:).tap { yield it }
        end

        # The propositions of +node+, extracted with what is known around it
        # (see HTM::PropositionContext)
        #
        # @param node [HTM::Models::Node]
        # @return [Array<HTM::PropositionService::Proposition>] text and speaker of each
        #
        def extract_for(node)
          HTM::PropositionService.extract_attributed(node.content, context: HTM::PropositionContext.for(node))
        end

        private

        # Extract the node's propositions, store each as a node, then hand
        # them the entities the node already mentions
        def propose(node, robot_id)
          propositions = extract_for(node)
          return if propositions.empty?

          node_id = node.id
          HTM.logger.info "GeneratePropositionsJob: Extracted #{propositions.length} propositions for node #{node_id}"
          created = create_proposition_nodes(propositions, source: node, robot_id:)
          HTM.logger.info "GeneratePropositionsJob: Created #{created} proposition nodes from node #{node_id}"
          HTM::EntityPropagation.to_propositions(node)
        end

        # Store each proposition (see .store_proposition) and enqueue the
        # enrichment of the new ones
        #
        # @param propositions [Array<HTM::PropositionService::Proposition>]
        # @return [Integer] propositions created or revived
        def create_proposition_nodes(propositions, source:, robot_id:)
          enrich = method(:enqueue_enrichment)
          propositions.uniq(&:text).count { store_proposition(it.text, source:, robot_id:, speaker: it.speaker, &enrich) }
        end

        # Enqueue the embedding and tag jobs of a new proposition node
        def enqueue_enrichment(proposition)
          node_id = proposition.id
          HTM::JobAdapter.enqueue(HTM::Jobs::GenerateEmbeddingJob, node_id:)
          HTM::JobAdapter.enqueue(HTM::Jobs::GenerateTagsJob, node_id:)
        end

        # The active node holding +text+, else the newest soft-deleted one
        def stored_proposition(text)
          content_hash = HTM::Models::Node.generate_content_hash(text)
          HTM::Models::Node.first(content_hash:) ||
            HTM::Models::Node.deleted.where(content_hash:).order(Sequel.desc(:deleted_at)).first
        end

        # Restore a soft-deleted proposition and credit it to its new source
        #
        # @return [Boolean] true when the node was revived
        #
        def revived?(node, source_node_id)
          return false unless node.deleted? && node.proposition?

          node.restore!
          node_id = node.id
          HTM::Models::NodeLink.of_kind(:derived_from).where(from_node_id: node_id).delete
          HTM::Models::NodeLink.link(from: node_id, to: source_node_id, kind: :derived_from, process: :proposition_job)
          true
        end
      end
    end
  end
end
