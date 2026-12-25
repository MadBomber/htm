# frozen_string_literal: true

require_relative '../errors'
require_relative '../tag_service'
require_relative '../tag_usage'
require_relative '../tag_propagation'
require_relative '../heading_tags'

require_relative 'node_lookup'
require_relative 'node_scope'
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
      singleton_class.prepend NodeScope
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

        # Link the node's tags: those of the subject headings in its file's
        # frontmatter, which need no call, else extracted ones. A text with
        # no subject ("Hi! How are you?") has no tags, which is a success too.
        def tag(node, timer)
          return if HTM::HeadingTags.apply(node).any?

          node_id = node.id
          tag_names = extract_tags_for(node)
          associate_tags(node_id, tag_names)
          timer.success
          HTM::TagPropagation.to_propositions(node_id) if HTM.config.proposition_tag_mode == :inherit
          HTM.logger.info "GenerateTagsJob: Generated #{tag_names.length} tags for node #{node_id}: #{tag_names.join(', ')}"
        end

        def extract_tags_for(node)
          HTM::TagService.extract(node.content, existing_ontology: HTM::TagUsage.sample_names)
        end

        # Link the node to the most specific of the tags, not to their ancestors
        def associate_tags(node_id, tag_names)
          HTM::Models::NodeTag.link_names(node_id:, names: tag_names)
          HTM::TagVocabulary.link(tag_names)
        end
      end
    end
  end
end
