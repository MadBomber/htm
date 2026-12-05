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
        return if node.metadata&.dig('is_proposition')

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

        # Store each new proposition as a node. Text already stored (an
        # earlier extraction, or repeated in this one) is skipped, except a
        # proposition soft-deleted with its old chunk, which is revived.
        # Each proposition takes the source's event time, unless it states
        # its own (read relative to when the source was recorded)
        def create_proposition_nodes(propositions, source:, robot_id:)
          source_node_id = source.id
          propositions.uniq.count do |text|
            existing = HTM::Models::Node.with_deleted.first(content_hash: HTM::Models::Node.generate_content_hash(text))
            next revived?(existing, source_node_id) if existing

            prop_node_id = HTM::Models::Node.create(
              content: text,
              token_count: HTM.count_tokens(text),
              metadata: { is_proposition: true, source_node_id: },
              **HTM::EventTime.for_derived_text(text, source)
            ).id
            HTM::Models::RobotNode.find_or_create(robot_id:, node_id: prop_node_id)
            HTM::JobAdapter.enqueue(HTM::Jobs::GenerateEmbeddingJob, node_id: prop_node_id)
            HTM::JobAdapter.enqueue(HTM::Jobs::GenerateTagsJob, node_id: prop_node_id)
            true
          end
        end

        # Restore a soft-deleted proposition and credit it to its new source
        #
        # @return [Boolean] true when the node was revived
        #
        def revived?(node, source_node_id)
          metadata = node.metadata.to_h
          return false unless node.deleted? && metadata['is_proposition']

          node.restore!
          node.update(metadata: metadata.merge('source_node_id' => source_node_id))
          true
        end
      end
    end
  end
end
