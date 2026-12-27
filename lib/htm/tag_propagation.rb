# frozen_string_literal: true

require_relative 'enrichment_stamp'
require_relative 'namespace'

class HTM
  # How propositions get their source's tags when proposition.tag_mode is
  # inherit: no model is asked about them.
  #
  # The tags job and the propositions job of a node run in parallel, so both
  # call .to_propositions when they finish: whichever runs last finds both
  # the source's tags and the propositions. Repeating it changes nothing, and
  # a soft-deleted link is not put back.
  #
  # Once the source is stamped as tagged (HTM::EnrichmentStamp::TAGS), so are
  # the propositions: they have all the tags they will get, if any.
  #
  # @example
  #   HTM::TagPropagation.to_propositions(source_node.id)  # => 6 (links made)
  #
  module TagPropagation
    # Link the tags of a source node to the propositions derived from it
    #
    # @param source_id [Integer] id of a node with propositions (derived_from links)
    # @return [Integer] links made
    #
    def self.to_propositions(source_id)
      db = HTM.db
      propositions = HTM::Models::Node.extracted_propositions.from_sources([source_id]).select(:id)
      tags = HTM::Models::NodeTag.where(node_id: source_id, tag_id: HTM::Models::Tag.select(:id)).select(:tag_id)
      pairs = db.from(propositions.as(:propositions)).cross_join(tags.as(:tags))
                .select(Sequel[:propositions][:id], Sequel[:tags][:tag_id], Sequel::CURRENT_TIMESTAMP)

      links = db[:node_tags].insert_conflict(target: %i[node_id tag_id]).returning(:id)
                            .insert(%i[node_id tag_id created_at], pairs).size
      stamp(source_id, propositions)
      links
    end

    # Stamp the propositions of a tagged source as tagged, under the domain
    # the source was tagged under
    #
    # @param source_id [Integer]
    # @param propositions [Sequel::Dataset] ids of its propositions
    # @return [Integer] nodes stamped
    #
    def self.stamp(source_id, propositions)
      nodes = HTM.db[:nodes].where(HTM::Namespace.condition(:nodes))
      stamped = EnrichmentStamp.stamped(EnrichmentStamp::TAGS)
      source = nodes.where(id: source_id).first(stamped) or return 0

      EnrichmentStamp.mark(nodes.where(id: propositions).exclude(stamped).select_map(:id), EnrichmentStamp::TAGS,
                           details: EnrichmentStamp.recorded_domain(source, EnrichmentStamp::TAGS))
    end
  end
end
