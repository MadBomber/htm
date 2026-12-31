# frozen_string_literal: true

require_relative '../tag_service'
require_relative '../tag_usage'
require_relative 'generate_tags_job'
require_relative 'node_batch'
require_relative 'node_scope'
require_relative 'llm_call_timer'

class HTM
  module Jobs
    # Background job that tags several nodes with one model call: the
    # propositions of one source, when proposition.tag_mode is batch.
    #
    # When a batch gives no usable reply, its nodes are tagged one at a time
    # by GenerateTagsJob, so no tag is ever guessed onto a node.
    # Each node tagged is stamped (GenerateTagsJob::STAMP), and run again, the
    # job leaves the stamped ones alone.
    #
    class GenerateTagsBatchJob
      extend NodeBatch
      extend NodeScope

      # Most texts in one call; a longer list makes more calls
      BATCH_SIZE = 20

      # The step a failure is recorded under (HTM::StepFailures)
      STEP = :tags

      # @param node_ids [Array<Integer>] IDs of the nodes to tag
      # @raise [StandardError] the first temporary failure, after all nodes were tried (see NodeBatch)
      #
      def self.perform(node_ids:) = in_scopes_of(node_ids) { work_on(it) }

      class << self
        private

        # Work on the nodes of one namespace
        def work_on(node_ids)
          pending = active_nodes(node_ids).reject { HTM::EnrichmentStamp.on?(it, GenerateTagsJob::STAMP) }
          in_batches(pending, size: BATCH_SIZE, single: GenerateTagsJob) { |nodes| tag(nodes) }
        end

        # Extract the tags of all +nodes+ in one call and link each its own
        def tag(nodes)
          timer = LlmCallTimer.start(job: 'tags', latency: :tag_latency, provider: HTM.configuration.tag_provider)
          lists = timer.measure do
            HTM::TagService.extract_batch(nodes.map(&:content), existing_ontology: HTM::TagUsage.sample_names)
          end
          nodes.zip(lists) { |node, names| GenerateTagsJob.store(node.id, names) }
          HTM.logger.info "GenerateTagsBatchJob: Tagged #{nodes.size} nodes with one call"
        end
      end
    end
  end
end
