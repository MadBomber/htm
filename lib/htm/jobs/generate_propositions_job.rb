# frozen_string_literal: true

require_relative '../errors'
require_relative '../proposition_service'
require_relative '../proposition_context'
require_relative '../entity_propagation'
require_relative '../forgetting'
require_relative '../near_duplicate'
require_relative '../tag_propagation'
require_relative 'proposition_enrichment'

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
        # Text already stored is not stored again: a proposition soft-deleted
        # with its old chunk is revived and linked to +source+, and an active
        # proposition extracted from another source counts one more statement
        # (see .restated?). Each proposition takes the source's event time,
        # unless it states its own (read relative to when the source was
        # recorded). Nothing is stored once +source+ has been forgotten: the
        # check and the write are one step for HTM::Forgetting, so a memory
        # forgotten while its propositions are extracted keeps none.
        #
        # @param text [String]
        # @param source [HTM::Models::Node]
        # @param robot_id [Integer]
        # @param speaker [String, nil] who said it; stored as metadata.speaker
        #   of a new proposition node
        # @yieldparam node [HTM::Models::Node] a new proposition node, to enrich.
        #   The block runs once the node is committed and the locks are
        #   released, so it may call a model or enqueue a job, and an error
        #   in it leaves the node stored.
        # @return [HTM::Models::Node, nil] the node created or revived; nil
        #   when the text was already stored or +source+ is forgotten
        #
        def store_proposition(text, source:, robot_id:, speaker: nil)
          source_id = source.id
          created = nil
          stored = HTM::CreationLock.hold(:node, HTM::Models::Node.generate_content_hash(text)) do
            HTM::Forgetting.while_live(source_id) do
              existing = stored_proposition(text)
              next created = HTM::Models::Node.create_proposition(text, source:, robot_id:, speaker:) unless existing
              next existing if revived?(existing, source_id)

              restated?(existing, source)
              nil
            end
          end
          yield created if created
          stored
        end

        # Counts +existing+, a proposition already stored, as stated once more
        # because +source+ says it too: its restated_count goes up by one and
        # it is linked derived_from +source+ as well. The link makes a re-run
        # over the same source count nothing. Left alone are a proposition
        # +source+ already yields, anything that is not an active proposition
        # of this job, and file chunks on either side (a chunk's propositions
        # follow the file's re-sync, which would drop the count with them).
        #
        # @param existing [HTM::Models::Node] the stored node holding the text
        # @param source [HTM::Models::Node] the node the text was extracted from now
        # @return [Boolean] true when the restatement was counted
        #
        def restated?(existing, source)
          return false unless restatement?(existing, source)

          HTM.db.transaction do
            HTM::Models::NodeLink.link(from: existing.id, to: source.id, kind: :derived_from, process: :proposition_job)
            existing.record_restatement!
          end
          true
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
        # them the entities the node already mentions; with those in place the
        # write-time merge of near duplicates can judge them (HTM::NearDuplicate)
        def propose(node, robot_id)
          propositions = extract_for(node)
          return if propositions.empty?

          node_id = node.id
          HTM.logger.info "GeneratePropositionsJob: Extracted #{propositions.length} propositions for node #{node_id}"
          created = create_proposition_nodes(propositions, source: node, robot_id:)
          HTM.logger.info "GeneratePropositionsJob: Created #{created} proposition nodes from node #{node_id}"
          HTM::EntityPropagation.to_propositions(node)
          HTM::NearDuplicate.after_entities(node)
        end

        # Store each proposition (see .store_proposition), then start the
        # enrichment of the new ones, together so that their model calls can
        # be shared (HTM::Jobs::PropositionEnrichment). A failure part of the
        # way does not lose the enrichment of those already stored.
        #
        # @param propositions [Array<HTM::PropositionService::Proposition>]
        # @return [Integer] propositions created or revived
        def create_proposition_nodes(propositions, source:, robot_id:)
          fresh = []
          propositions.uniq(&:text).count do |proposition|
            store_proposition(proposition.text, source:, robot_id:, speaker: proposition.speaker) { fresh << it.id }
          end
        ensure
          PropositionEnrichment.enqueue(fresh, source_id: source.id)
        end

        # The active node holding +text+, else the newest soft-deleted one
        def stored_proposition(text)
          content_hash = HTM::Models::Node.generate_content_hash(text)
          HTM::Models::Node.first(content_hash:) ||
            HTM::Models::Node.deleted.where(content_hash:).order(Sequel.desc(:deleted_at)).first
        end

        # Whether +existing+ may be counted as restated by +source+ (see .restated?)
        def restatement?(existing, source)
          return false if existing.deleted? || source.source_id || !existing.extracted_proposition?

          sources = HTM::Models::NodeLink.proposition_ids.where(from_node_id: existing.id).select_map(:to_node_id)
          return false if sources.include?(source.id)

          HTM.db[:nodes].where(id: sources).exclude(source_id: nil).empty?
        end

        # Restore a soft-deleted proposition and credit it to its new source
        #
        # @return [Boolean] true when the node was revived
        #
        def revived?(node, source_node_id)
          return false unless node.deleted? && node.proposition?

          node.restore!
          node_id = node.id
          links   = HTM::Models::NodeLink.of_kind(:derived_from).where(from_node_id: node_id)
          sources = links.where(process: 'proposition_job').count
          links.delete
          HTM::Models::NodeLink.link(from: node_id, to: source_node_id, kind: :derived_from, process: :proposition_job)
          # one source left, so one statement: HTM::Forgetting compares the two
          HTM::Forgetting.uncount_statements([node_id], sources - 1) if sources > 1
          true
        end
      end
    end
  end
end
