# frozen_string_literal: true

class HTM
  # Starts the enrichment of a remembered node: links manual tags right away
  # and enqueues the background jobs that add its embedding, extracted tags
  # and (when enabled) propositions. Enqueue failures are logged, never raised,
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
      enqueue_embedding_job
      enqueue_tags_job(tags)
      enqueue_propositions_job if HTM.config.extract_propositions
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
      HTM::JobAdapter.enqueue(HTM::Jobs::GenerateEmbeddingJob, node_id: @node_id)
    rescue StandardError => e
      HTM.logger.error "Failed to enqueue embedding job for node #{@node_id}: #{e.message}"
    end

    def enqueue_tags_job(manual_tags)
      manual_tags.each { link_tag_with_ancestors(it) }
      HTM::JobAdapter.enqueue(HTM::Jobs::GenerateTagsJob, node_id: @node_id)
    rescue StandardError => e
      HTM.logger.error "Failed to enqueue tags job for node #{@node_id}: #{e.message}"
    end

    def enqueue_propositions_job
      HTM::JobAdapter.enqueue(HTM::Jobs::GeneratePropositionsJob, node_id: @node_id, robot_id: @robot_id)
    rescue StandardError => e
      HTM.logger.error "Failed to enqueue propositions job for node #{@node_id}: #{e.message}"
    end
  end
end
