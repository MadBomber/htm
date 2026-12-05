# frozen_string_literal: true

require_relative '../errors'
require_relative '../proposition_service'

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
        def made_by_this_job?(node)
          !HTM::Models::NodeLink.where(from_node_id: node.id, kind: 'derived_from', process: 'proposition_job').empty?
        end

        private

        # Extract the node's propositions and store each as a node
        def propose(node, robot_id)
          propositions = HTM::PropositionService.extract(node.content)
          return if propositions.empty?

          node_id = node.id
          HTM.logger.info "GeneratePropositionsJob: Extracted #{propositions.length} propositions for node #{node_id}"
          created = create_proposition_nodes(propositions, source: node, robot_id:)
          HTM.logger.info "GeneratePropositionsJob: Created #{created} proposition nodes from node #{node_id}"
        end

        # Store each new proposition as a node linked derived_from its
        # source. Text already stored (an earlier extraction, or repeated in
        # this one) is skipped, except a proposition soft-deleted with its
        # old chunk, which is revived and linked to the new source.
        # Each proposition takes the source's event time, unless it states
        # its own (read relative to when the source was recorded)
        def create_proposition_nodes(propositions, source:, robot_id:)
          source_node_id = source.id
          propositions.uniq.count do |text|
            existing = stored_proposition(text)
            next revived?(existing, source_node_id) if existing

            prop_node_id = HTM::Models::Node.create_proposition(text, source:, robot_id:).id
            HTM::JobAdapter.enqueue(HTM::Jobs::GenerateEmbeddingJob, node_id: prop_node_id)
            HTM::JobAdapter.enqueue(HTM::Jobs::GenerateTagsJob, node_id: prop_node_id)
            true
          end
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
