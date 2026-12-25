# frozen_string_literal: true

require_relative '../embedding_service'
require_relative '../tag_service'
require_relative '../tag_propagation'

class HTM
  module Jobs
    # Starts the embedding and tagging of the propositions just extracted from
    # one source, with as few model calls as the settings allow.
    #
    # - Embeddings: one request for all of them, when
    #   proposition.batch_embeddings is on and the generator can.
    # - Tags: by proposition.tag_mode, one call for each, one for all of them
    #   (when the extractor can), or none (they take the source's tags).
    #
    # Whatever cannot be done together is enqueued as one job per proposition.
    #
    module PropositionEnrichment
      class << self
        # @param node_ids [Array<Integer>] ids of new proposition nodes; may be
        #   empty, when every proposition was stored before
        # @param source_id [Integer] id of the node they were extracted from
        # @return [void]
        #
        def enqueue(node_ids, source_id:)
          jobs(node_ids).each { |job, params| HTM::JobAdapter.enqueue(job, **params) }
          HTM::TagPropagation.to_propositions(source_id) if HTM.config.proposition_tag_mode == :inherit
        end

        # The jobs to run for the propositions
        #
        # @param node_ids [Array<Integer>]
        # @param config [HTM::Config]
        # @return [Array<Array(Class, Hash)>] [job class, its parameters] pairs
        #
        def jobs(node_ids, config: HTM.config)
          several = node_ids.size > 1
          mode = config.proposition_tag_mode
          embeddings = if several && config.proposition_batch_embeddings && HTM::EmbeddingService.batches?
                         [[GenerateEmbeddingsBatchJob, { node_ids: }]]
                       else
                         one_each(GenerateEmbeddingJob, node_ids)
                       end
          return embeddings if mode == :inherit
          return [*embeddings, [GenerateTagsBatchJob, { node_ids: }]] if several && mode == :batch && HTM::TagService.batches?

          embeddings + one_each(GenerateTagsJob, node_ids)
        end

        private

        def one_each(job, node_ids) = node_ids.map { |node_id| [job, { node_id: }] }
      end
    end
  end
end
