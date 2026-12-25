# frozen_string_literal: true

class HTM
  module Bench
    # How a run's tags are spread over its nodes. A few tags that nearly
    # every node carries say nothing about any of them, and make the tag
    # source match everything.
    module TagSpread
      class << self
        # @param database [Sequel::Database]
        # @return [Integer] nodes carrying the most common tag; 0 without tags
        def most_common_nodes(database = HTM.db)
          database[:node_tags].group_and_count(:tag_id).from_self.max(:count) || 0
        end

        # The figures of a run. In a pooled run each count is the sum of the
        # corpora's, so the last figure is their average, weighted by nodes.
        #
        # @param ingest [Hash] a result's "ingest" (see Database.stored)
        # @return [Hash{String => Numeric}] empty for a result that has no
        #   tag counts (an older one) or no nodes
        def figures(ingest)
          tags, links, common, nodes = ingest.values_at("tags", "node_tags", "most_common_tag_nodes", "nodes")
          return {} unless tags && links && common && nodes.to_i.positive?

          { "distinct tags" => tags, "tag links per node" => links.fdiv(nodes).round(3),
            "most common tag share" => common.fdiv(nodes).round(3) }
        end

        # @param ingest [Hash] a result's "ingest"
        # @return [String, nil] the figures on one line; nil when there are none
        def line(ingest)
          distinct, per_node, share = figures(ingest).values
          return unless distinct

          "Tag spread: #{distinct} distinct tags, #{per_node} links per node, the most common tag on #{(share * 100).round(1)}% of nodes"
        end
      end
    end
  end
end
