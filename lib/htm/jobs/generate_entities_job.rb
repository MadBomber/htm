# frozen_string_literal: true

require_relative '../errors'
require_relative '../entity_text'
require_relative '../entity_service'
require_relative '../document_annotations'
require_relative '../entity_resolver'
require_relative '../entity_propagation'
require_relative '../enrichment_stamp'
require_relative '../near_duplicate'
require_relative '../step_failures'

require_relative 'node_lookup'
require_relative 'node_scope'
require_relative 'failure'
require_relative 'llm_call_timer'

class HTM
  module Jobs
    # Background job to find the named entities a node mentions and link
    # the node to them.
    #
    # A source node or file chunk gets one extraction call
    # (HTM::EntityService), or none when its file is already annotated
    # (HTM::DocumentAnnotations); each mention is resolved to an entity and stored
    # (HTM::EntityResolver), then handed down to the propositions already
    # derived from the node (HTM::EntityPropagation). A proposition gets no
    # extraction call: it inherits from its sources. Only a node the
    # propositions job stored counts as one
    # (HTM::Models::Node#extracted_proposition?); a file chunk, or a node
    # remembered with status extracted, is extracted like any other. A node
    # that gained mentions gets its relationship edges recomputed
    # (GenerateRelationshipsJob), as it does after tagging.
    #
    # Every extraction that succeeds, whether it finds mentions or none,
    # stamps the node (HTM::EnrichmentStamp, metadata.enrichment.entities),
    # so neither `htm enrich process_entities` nor a second run of the job
    # asks about it again: a second run only repeats what follows the
    # extraction. A failed extraction or an open circuit leaves no stamp.
    #
    # @see ADR-016: Async Embedding and Tag Generation
    #
    class GenerateEntitiesJob
      extend NodeLookup
      extend NodeScope

      # What the job stamps a node it has examined with (HTM::EnrichmentStamp)
      STAMP = :entities

      # The step a failure is recorded under (HTM::StepFailures)
      STEP = :entities

      # Generate entity mentions for a node
      #
      # @param node_id [Integer] ID of the node to process
      # @param rebuild [Boolean] replace the node's mentions (see .rebuild),
      #   raising what fails, as a queue that runs a failed rebuild again needs
      # @raise [StandardError] whatever fails (see HTM::Jobs::Failure)
      #
      def self.perform(node_id:, rebuild: false)
        in_scope_of(node_id) do
          next rebuilt(node_id) if rebuild

          # A failed rebuild is not undone by a run that extracts nothing
          examine(node_id).tap { HTM::StepFailures.succeeded(node_id, STEP, rebuild: false) }
        end
      end

      # Replace a node's mentions with freshly found ones. A source node or
      # file chunk is extracted again, and only when that succeeds are its
      # old mentions deleted and the new ones stored; the propositions
      # derived from it then lose their mentions and inherit again. A
      # proposition only inherits again. A node extracted again is stamped
      # as examined afresh. Mentions linked by hand
      # (HTM::EntityResolver.link) are not told apart and go too.
      #
      # @param node_id [Integer] ID of the node to process
      # @return [Integer, nil] mentions the node has afterwards; nil when the
      #   node is gone or extraction failed (its mentions are then unchanged)
      #
      def self.rebuild(node_id:)
        perform(node_id:, rebuild: true)
      rescue StandardError => e
        Failure.log(self, { node_id: }, e)
        in_scope_of(node_id) { HTM::StepFailures.record([node_id], STEP, e, rebuild: true) }
        nil
      end

      class << self
        # The known entity names shown to the extractor, by type
        #
        # @param config [HTM::Config]
        # @return [Hash{String => Array<String>}]
        def existing_entities(config = HTM.config)
          HTM::Models::Entity.names_by_type(config.entity_types, limit: config.entity_context_limit)
        end

        private

        # Replace the mentions of an active node (see .rebuild)
        #
        # @return [Integer, nil] mentions the node has; nil when it is gone
        def rebuilt(node_id)
          node = find_node(node_id) or return

          node.extracted_proposition? ? reinherit(node) : reextract(node)
          HTM::JobAdapter.enqueue(HTM::Jobs::GenerateRelationshipsJob, node_id:)
          HTM::StepFailures.succeeded(node_id, STEP)
          HTM::Models::NodeEntity.for_node(node_id).count
        end

        # Find the node's mentions, or those found before, and pass them on
        def examine(node_id)
          node = find_node(node_id) or return
          return inherit(node) if node.extracted_proposition?

          pass_on(node, HTM::EnrichmentStamp.on?(node, STAMP) ? HTM::Models::NodeEntity.for_node(node_id).all : recognize(node))
        end

        # Extract the node's mentions, link them and stamp the node as examined.
        # A file that is annotated already needs no call.
        #
        # @return [Array<HTM::Models::NodeEntity>]
        def recognize(node)
          annotated = HTM::DocumentAnnotations.mentions(node)
          linked = annotated ? record(node, annotated) : extract(node)
          HTM.logger.info "GenerateEntitiesJob: Linked #{linked.size} entity mentions to node #{node.id}"
          linked
        end

        # Ask the extractor for the node's mentions and store them
        def extract(node)
          timer = LlmCallTimer.start(job: 'entities', latency: :entity_latency, provider: HTM.configuration.entity_provider)
          timer.measure { record(node, HTM::EntityService.extract(node.content, existing_entities:)) }
        end

        # Pass the node's mentions down to its propositions, then queue its
        # relationships. The write-time merge of near duplicates waited for
        # these entities (HTM::NearDuplicate.after_entities); a node it folds
        # away is not related.
        def pass_on(node, linked)
          HTM::EntityPropagation.to_propositions(node)
          folded = HTM::NearDuplicate.after_entities(node).map { it[:dropped] }
          relate(node, linked) unless folded.include?(node.id)
        end

        # Link the extracted +mentions+ (there may be none) to the node and
        # stamp it as examined
        #
        # @return [Array<HTM::Models::NodeEntity>]
        def record(node, mentions)
          HTM::EntityResolver.link_mentions(node, mentions).tap { HTM::EnrichmentStamp.mark(node.id, STAMP) }
        end

        # A proposition takes the entities of its sources that it names
        def inherit(proposition)
          relate(proposition, HTM::EntityPropagation.inherit(proposition))
        end

        # Queue the node's relationship edges when it gained mentions
        def relate(node, mentions)
          HTM::JobAdapter.enqueue(HTM::Jobs::GenerateRelationshipsJob, node_id: node.id) if mentions.any?
        end

        # Find the node's mentions again (with the people and other entities its
        # file's frontmatter names), store them in place of the old
        # ones and stamp the node afresh, then let its propositions inherit again
        def reextract(node)
          found = HTM::DocumentAnnotations.mentions(node) || HTM::EntityService.extract(node.content, existing_entities:)
          mentions = [HTM::Loaders::FrontmatterPeople, HTM::Loaders::FrontmatterEntities].flat_map { it.mentions(node) }
          replace_mentions(node) { record(node, found + mentions) }
          HTM::Models::Node.extracted_propositions.from_sources([node.id]).all.each { reinherit(it) }
        end

        # Drop a proposition's mentions and let it inherit from its sources again
        def reinherit(proposition)
          replace_mentions(proposition) { HTM::EntityPropagation.inherit(proposition) }
        end

        # Delete the node's mentions and store what the block links, as one change
        def replace_mentions(node)
          HTM.db.transaction do
            HTM::Models::NodeEntity.for_node(node.id).delete
            yield
          end
        end
      end
    end
  end
end
