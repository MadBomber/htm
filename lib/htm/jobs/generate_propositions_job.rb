# frozen_string_literal: true

require_relative '../errors'
require_relative '../proposition_service'
require_relative '../proposition_context'
require_relative '../entity_propagation'
require_relative '../forgetting'
require_relative '../near_duplicate'
require_relative '../tag_propagation'
require_relative '../enrichment_stamp'
require_relative '../step_failures'
require_relative 'proposition_enrichment'

require_relative 'node_lookup'
require_relative 'node_scope'
require_relative 'failure'

class HTM
  module Jobs
    # Background job to extract propositions from nodes and create new nodes
    #
    # The propositions of a node are stored together with a stamp on it
    # (HTM::EnrichmentStamp, metadata.enrichment.propositions), in one
    # transaction: a run that is cut short leaves none of them, and a second
    # run of a finished job does not ask the model again. It only starts the
    # enrichment of the propositions that still lack theirs.
    #
    # @see PropositionService
    #
    class GeneratePropositionsJob
      extend NodeLookup
      extend NodeScope

      # What the job stamps a node it has extracted from with (HTM::EnrichmentStamp)
      STAMP = :propositions

      # The step a failure is recorded under (HTM::StepFailures)
      STEP = :propositions

      # Times the propositions of a node are stored again after a deadlock
      STORE_RETRIES = 3

      # Generate propositions for a node
      #
      # @param node_id [Integer] ID of the node to process
      # @param robot_id [Integer] ID of the robot that owns this node
      # @raise [StandardError] whatever fails (see HTM::Jobs::Failure)
      #
      def self.perform(node_id:, robot_id:)
        in_scope_of(node_id) { yield_from(node_id, robot_id).tap { HTM::StepFailures.succeeded(node_id, STEP) } }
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
          created = nil
          # in this order: see HTM::NodeMerge.lock_shared
          stored = HTM::Forgetting.while_live(source.id) do
            HTM::CreationLock.hold(:node, HTM::Models::Node.generate_content_hash(text)) do
              existing = stored_proposition(text)
              next created = HTM::Models::Node.create_proposition(text, source:, robot_id:, speaker:) unless existing
              next existing if revived?(existing, source)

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

        # Extract and store the node's propositions, or take up what an earlier
        # run left undone, and start their enrichment
        def yield_from(node_id, robot_id)
          node = find_node(node_id) or return
          return if made_by_this_job?(node)

          fresh = HTM::EnrichmentStamp.on?(node, STAMP) ? unfinished(node_id) : propose(node, robot_id)
          return unless fresh # forgotten meanwhile

          PropositionEnrichment.enqueue(fresh, source_id: node_id)
          HTM::EntityPropagation.to_propositions(node)
          HTM::NearDuplicate.after_entities(node)
        end

        # Extract the node's propositions and store them
        #
        # @return [Array<Integer>, nil] ids of the new proposition nodes; nil
        #   when the node was forgotten while they were extracted
        def propose(node, robot_id)
          propositions = extract_for(node)
          fresh, count = store_all(propositions, node, robot_id)
          outcome = fresh ? "stored #{count}" : 'stored none: it was forgotten meanwhile'
          HTM.logger.info "GeneratePropositionsJob: Extracted #{propositions.length} propositions for node #{node.id}, #{outcome}"
          fresh
        end

        # Store every proposition and stamp the source, all or nothing. A
        # proposition that cannot be stored is logged, left out and noted on
        # the stamp (left_out: the error of each). A source
        # that has been forgotten gets neither, so that the job can extract
        # from it again once it is restored; it cannot be forgotten before
        # this is committed.
        #
        # @param propositions [Array<HTM::PropositionService::Proposition>]
        # @param node [HTM::Models::Node] the source
        # @return [Array(Array<Integer>, Integer)] ids of the new nodes, to
        #   enrich, and how many propositions were created or revived; nil
        #   when the source is forgotten
        def store_all(propositions, node, robot_id)
          source_id = node.id
          HTM.db.transaction(**retry_options) do
            HTM::Forgetting.while_live(source_id) do
              fresh = []
              left_out = []
              count = propositions.uniq(&:text).count { store_one(it, fresh, left_out, source: node, robot_id:) }
              HTM::EnrichmentStamp.mark(source_id, STAMP, details: HTM::StepFailures.left_out_note(left_out))
              [fresh, count]
            end
          end
        end

        # Two jobs storing the same texts can deadlock; Sequel then repeats
        # the transaction. It cannot repeat one that is part of another.
        def retry_options
          HTM.db.in_transaction? ? {} : { retry_on: Sequel::SerializationFailure, num_retries: STORE_RETRIES }
        end

        # Store one proposition (see .store_proposition) within the
        # transaction. When another job stores the same text first, the
        # second try finds it.
        #
        # @param fresh [Array<Integer>] takes the id of a new node
        # @param left_out [Array<StandardError>] takes the error when it cannot be stored
        # @param origin [Hash] source: and robot_id:
        # @return [HTM::Models::Node, nil] nil also when it cannot be stored
        # @raise [StandardError] a temporary failure
        def store_one(proposition, fresh, left_out, **origin)
          tries ||= 0
          HTM.db.transaction(savepoint: true) do
            store_proposition(proposition.text, speaker: proposition.speaker, **origin) { fresh << it.id }
          end
        rescue Sequel::UniqueConstraintViolation
          (tries += 1) < 2 ? retry : raise
        rescue StandardError => e
          raise if Failure.temporary?(e)

          leave_out(e, left_out, origin[:source])
        end

        # Log a proposition that cannot be stored and keep its error for the stamp
        #
        # @return [nil]
        def leave_out(error, left_out, source)
          Failure.log(self, { node_id: source.id }, error, note: 'the proposition is left out')
          left_out << error
          nil
        end

        # The propositions of a node that have no embedding, or neither a tag
        # nor the stamp of the tags job
        #
        # @param source_id [Integer]
        # @return [Array<Integer>] their ids
        def unfinished(source_id)
          nodes = HTM::Models::Node.extracted_propositions.from_sources([source_id]).order(:id).all
          tagged = HTM.config.proposition_tag_mode == :inherit ? nodes.map(&:id) : tagged_ids(nodes)
          nodes.reject { it.embedding && tagged.include?(it.id) }.map(&:id)
        end

        # @param nodes [Array<HTM::Models::Node>]
        # @return [Array<Integer>] ids of those the tags job is done with
        def tagged_ids(nodes)
          stamped = nodes.select { HTM::EnrichmentStamp.on?(it, GenerateTagsJob::STAMP) }.map(&:id)
          stamped | HTM::Models::NodeTag.where(node_id: nodes.map(&:id)).distinct.select_map(:node_id)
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

          HTM::EnrichmentStamp.own_nodes(sources).exclude(source_id: nil).empty?
        end

        # Restore a soft-deleted proposition and credit it to its new source
        #
        # @return [Boolean] true when the node was revived
        #
        def revived?(node, source)
          return false unless node.deleted? && node.proposition?

          node.restore!
          node_id = node.id
          links   = HTM::Models::NodeLink.of_kind(:derived_from).where(from_node_id: node_id)
          sources = links.where(process: 'proposition_job').count
          links.delete
          HTM::Models::NodeLink.link(from: node_id, to: source.id, kind: :derived_from, process: :proposition_job)
          # one source left, so one statement: HTM::Forgetting compares the two
          HTM::Forgetting.uncount_statements([node_id], sources - 1) if sources > 1
          true
        end
      end
    end
  end
end
