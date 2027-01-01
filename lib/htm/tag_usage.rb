# frozen_string_literal: true

class HTM
  # How widely the stored tags are used, and which of them are worth offering
  # to the tag extractor as paths to reuse.
  #
  # A tag that most memories carry says nothing about any of them. Shown to
  # the model as an existing path it is used again, so it spreads further.
  # Such over-used tags stay on their nodes; they are only left out of the
  # sample in the tag prompt.
  #
  module TagUsage
    # The newest active nodes a tag's share is measured over. It bounds the
    # query, which runs on every tagging job, whatever the size of the
    # database; with no more nodes than this the share is exact.
    WINDOW = 1000

    # Nodes a tag must be on before it can count as over-used. In a store of
    # a few memories every tag is on a large share of them.
    MIN_NODES = 10

    class << self
      # Existing tags to show the tag extractor: the newest ones, without the
      # over-used and the reserved (HTM::ReservedTags)
      #
      # @param limit [Integer] most names returned
      # @param max_share [Float] see .overused_ids
      # @return [Array<String>] tag names, newest first
      #
      def sample_names(limit: 100, max_share: HTM.config.tag_max_sample_share)
        tags = HTM::Models::Tag.exclude(Sequel.lit(HTM::ReservedTags.sql('tags'))).order(Sequel.desc(:created_at)).limit(limit)
        tags = tags.exclude(id: overused_ids(max_share)) if limits?(max_share)
        tags.select_map(:name)
      end

      # +names+ without those of over-used tags
      #
      # @param names [Array<String>]
      # @param max_share [Float] see .overused_ids
      # @return [Array<String>]
      #
      def without_overused(names, max_share: HTM.config.tag_max_sample_share)
        return names if names.empty? || !limits?(max_share)

        names - HTM::Models::Tag.where(id: overused_ids(max_share)).select_map(:name)
      end

      # Ids of the tags linked to more than +max_share+ of the newest active
      # nodes (see WINDOW) and to at least MIN_NODES of them
      #
      # @param max_share [Float] 0.0 to 1.0
      # @return [Sequel::Dataset] of one column, tag_id
      #
      def overused_ids(max_share)
        uses = Sequel.function(:count).*
        newest = HTM.db[:newest_nodes]
        most = newest.select(uses) * max_share

        newest.with(:newest_nodes, newest_nodes)
              .cross_join(links_of_newest.lateral.as(:links))
              .group(:tag_id)
              .having { (uses >= MIN_NODES) & (uses > most) }
              .select(:tag_id)
      end

      private

      # A share of 1.0 rules nothing out: no tag is on more than every node
      def limits?(max_share) = max_share < 1.0

      def newest_nodes = HTM::Models::Node.order(Sequel.desc(:id)).limit(WINDOW).select(:id)

      # The tag links of one row of newest_nodes. OFFSET 0 keeps PostgreSQL
      # from flattening the subquery: it would then expect the join to read
      # much of node_tags and scan all of it, instead of looking up each node.
      def links_of_newest
        HTM.db[:node_tags].where(node_id: Sequel[:newest_nodes][:id], deleted_at: nil).select(:tag_id).offset(0)
      end
    end
  end
end
