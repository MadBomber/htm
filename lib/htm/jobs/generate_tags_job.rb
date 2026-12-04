# frozen_string_literal: true

require_relative '../errors'
require_relative '../tag_service'

require_relative 'node_lookup'
require_relative 'failure_logging'
require_relative 'llm_call_timer'

class HTM
  module Jobs
    # Background job to generate and associate tags for nodes
    #
    # @see ADR-016: Async Embedding and Tag Generation
    # @see ADR-015: Hierarchical Tag Ontology and LLM Extraction
    #
    class GenerateTagsJob
      extend NodeLookup
      extend FailureLogging

      # Generate tags for a node
      #
      # @param node_id [Integer] ID of the node to process
      #
      def self.perform(node_id:)
        node = find_node(node_id) or return

        timer = LlmCallTimer.start(job: 'tags', latency: :tag_latency, provider: HTM.configuration.tag_provider)
        begin
          tag(node, timer)
        rescue HTM::CircuitBreakerOpenError
          timer.circuit_open
          log_circuit_open(node_id)
        rescue StandardError => e
          timer.error
          log_failure(node_id, e, known: { HTM::TagError => 'Failed', Sequel::ValidationFailed => 'Failed' })
        end
      end

      class << self
        private

        # Extract and link the node's tags, record success, then queue relationships
        def tag(node, timer)
          tag_names = extract_tags_for(node)
          return if tag_names.empty?

          node_id = node.id
          associate_tags(node_id, tag_names)
          timer.success
          HTM.logger.info "GenerateTagsJob: Generated #{tag_names.length} tags for node #{node_id}: #{tag_names.join(', ')}"

          HTM::JobAdapter.enqueue(HTM::Jobs::GenerateRelationshipsJob, node_id:)
        end

        def extract_tags_for(node)
          existing_ontology = HTM::Models::Tag
                              .order(Sequel.desc(:created_at))
                              .limit(100)
                              .select_map(:name)
          HTM::TagService.extract(node.content, existing_ontology:)
        end

        def associate_tags(node_id, tag_names)
          tag_names.each { link_tag(node_id, it) }
        end

        # Link a node to a tag and every ancestor of the tag
        def link_tag(node_id, tag_name)
          HTM::Models::Tag.find_or_create_with_ancestors(tag_name).each do |tag|
            HTM::Models::NodeTag.link(node_id:, tag_id: tag.id)
          end
        end
      end
    end
  end
end
