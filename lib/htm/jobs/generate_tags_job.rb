# frozen_string_literal: true

require_relative '../errors'
require_relative '../tag_service'
require_relative '../tag_usage'
require_relative '../tag_propagation'
require_relative '../heading_tags'
require_relative '../enrichment_stamp'
require_relative '../step_failures'

require_relative 'node_lookup'
require_relative 'node_scope'
require_relative 'llm_call_timer'

class HTM
  module Jobs
    # Background job to generate and associate tags for nodes
    #
    # A node the model answered for is stamped (HTM::EnrichmentStamp,
    # metadata.enrichment.tags), also when the answer was that it has no
    # tags. A failure leaves no stamp. A stamped node is not asked about again:
    #
    # - by .perform_once, which a queue runs: the stamp is enough
    # - by .perform, when it also still has tags. Without any it is asked
    #   again, so removing tags and performing the job tags a node afresh
    #   (`htm tags rebuild` does that).
    #
    # To have a queue tag a node again, clear its stamp first
    # (HTM::EnrichmentStamp.clear).
    #
    # @see ADR-016: Async Embedding and Tag Generation
    # @see ADR-015: Hierarchical Tag Ontology and LLM Extraction
    #
    class GenerateTagsJob
      extend NodeLookup
      extend NodeScope

      # What the job stamps a node it has tagged with (HTM::EnrichmentStamp)
      STAMP = HTM::EnrichmentStamp::TAGS

      # The step a failure is recorded under (HTM::StepFailures)
      STEP = :tags

      # Generate tags for a node
      #
      # @param node_id [Integer] ID of the node to process
      # @raise [StandardError] whatever fails (see HTM::Jobs::Failure)
      #
      def self.perform(node_id:) = in_scope_of(node_id) { succeed(node_id) { |node| tagged?(node) } }

      # The same for a queue, which may run a finished job again
      # (HTM::Jobs::Runner): a node the model found no tags for is done too
      #
      # @param node_id [Integer] ID of the node to process
      # @raise [StandardError] whatever fails (see HTM::Jobs::Failure)
      #
      def self.perform_once(node_id:) = in_scope_of(node_id) { succeed(node_id) { |node| HTM::EnrichmentStamp.on?(node, STAMP) } }

      class << self
        # Link a node to the most specific of the tags, not to their
        # ancestors, and stamp it as tagged
        #
        # @param node_id [Integer]
        # @param names [Array<String>] validated tag names; there may be none
        # @return [void]
        #
        def store(node_id, names)
          HTM::Models::NodeTag.link_names(node_id:, names:)
          HTM::TagVocabulary.link(names)
          HTM::EnrichmentStamp.mark(node_id, STAMP)
        end

        # @param node [HTM::Models::Node]
        # @return [Boolean] whether the job has tagged the node and it still has tags
        #
        def tagged?(node) = HTM::EnrichmentStamp.on?(node, STAMP) && !HTM::Models::NodeTag.for_node(node.id).empty?

        private

        # Tag the node unless the block says it is done, then pass its tags on
        #
        # @yieldparam node [HTM::Models::Node]
        # @yieldreturn [Boolean] whether the node needs no call
        def run(node_id)
          node = find_node(node_id) or return
          # Subject headings in the file's frontmatter need no call
          return if HTM::HeadingTags.apply(node).any?

          tag(node) unless yield node
          HTM::TagPropagation.to_propositions(node_id) if HTM.config.proposition_tag_mode == :inherit
        end

        # .run, then drop the record of an earlier failure
        def succeed(node_id, &) = run(node_id, &).tap { HTM::StepFailures.succeeded(node_id, STEP) }

        # Extract the node's tags and store them. A text with no subject
        # ("Hi! How are you?") has no tags, which is a success too.
        def tag(node)
          node_id = node.id
          timer = LlmCallTimer.start(job: 'tags', latency: :tag_latency, provider: HTM.configuration.tag_provider)
          names = timer.measure { extract_tags_for(node).tap { store(node_id, it) } }
          HTM.logger.info "GenerateTagsJob: Generated #{names.length} tags for node #{node_id}: #{names.join(', ')}"
        end

        def extract_tags_for(node)
          HTM::TagService.extract(node.content, existing_ontology: HTM::TagUsage.sample_names)
        end
      end
    end
  end
end
