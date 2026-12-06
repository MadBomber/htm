# frozen_string_literal: true

class HTM
  # Starts the enrichment of a remembered node: links manual tags right away
  # and enqueues the background jobs that add its embedding, extracted tags
  # and (when enabled) propositions and entities. Enqueue failures are logged, never raised,
  # so remembering never fails because a job backend is down.
  class NodeEnrichment
    # @param node_id [Integer] ID of the remembered node
    # @param robot_id [Integer] ID of the robot that remembered it
    def initialize(node_id, robot_id:)
      @node_id  = node_id
      @robot_id = robot_id
    end

    # Enrichment for a newly created node
    #
    # Propositions themselves never come through here: the proposition job
    # stores them directly (Node.create_proposition).
    #
    # @param tags [Array<String>] Manual tags to link now
    # @return [void]
    #
    def enrich_new(tags:)
      config = HTM.config
      enqueue_embedding_job
      enqueue_tags_job(tags)
      enqueue_propositions_job if config.extract_propositions
      enqueue_entities_job if config.extract_entities
    end

    # Links manual tags to a node that already existed
    #
    # @param tags [Array<String>] Manual tags
    # @return [void]
    #
    def add_manual_tags(tags)
      return if tags.empty?

      HTM::Models::Node[@node_id].add_tags(tags)
      HTM.logger.info "Added #{tags.length} manual tags to existing node #{@node_id}"
    end

    # Links a tag and all its ancestors to the node. For
    # "database:postgresql:extensions" that is "database",
    # "database:postgresql" and "database:postgresql:extensions".
    #
    # @param tag_name [String] Hierarchical tag name
    # @return [void]
    #
    def link_tag_with_ancestors(tag_name)
      HTM::Models::Tag.find_or_create_with_ancestors(tag_name).each do |tag|
        HTM::Models::NodeTag.link(node_id: @node_id, tag_id: tag.id)
      end
    end

    private

    def enqueue_embedding_job
      enqueue(HTM::Jobs::GenerateEmbeddingJob, 'embedding')
    end

    def enqueue_tags_job(manual_tags)
      manual_tags.each { link_tag_with_ancestors(it) }
      enqueue(HTM::Jobs::GenerateTagsJob, 'tags')
    rescue StandardError => e
      HTM.logger.error "Failed to enqueue tags job for node #{@node_id}: #{e.message}"
    end

    def enqueue_propositions_job
      enqueue(HTM::Jobs::GeneratePropositionsJob, 'propositions', robot_id: @robot_id)
    end

    def enqueue_entities_job
      enqueue(HTM::Jobs::GenerateEntitiesJob, 'entities')
    end

    # Enqueue a job for the node, logging (not raising) a failure to do so
    def enqueue(job, label, **params)
      HTM::JobAdapter.enqueue(job, node_id: @node_id, **params)
    rescue StandardError => e
      HTM.logger.error "Failed to enqueue #{label} job for node #{@node_id}: #{e.message}"
    end
  end
end
