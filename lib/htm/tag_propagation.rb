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

    # Take tags off the propositions of a source that has lost them, or is
    # about to: the counterpart of .to_propositions, which never removes any.
    #
    # A proposition keeps a tag that another of its sources has. The links are
    # deleted for good, so the tags can come back with .to_propositions.
    #
    # @param source_id [Integer] id of a node with propositions
    # @param names [Array<String>] the tags it lost
    # @param except [Array<Integer>, Sequel::Dataset] ids of propositions to leave alone
    # @return [Integer] links deleted
    #
    def self.withdraw(source_id, names, except: [])
      db      = HTM.db
      derived = db[:node_links].where(kind: 'derived_from')
      nodes   = db[:nodes].where(HTM::Namespace.condition(:nodes)).where(epistemic_status: 'extracted', source_id: nil)
                          .where(id: derived.where(to_node_id: source_id).select(:from_node_id)).exclude(id: except)

      links = HTM::Models::NodeTag.with_deleted.where(node_id: nodes.select(:id), tag_id: HTM::Models::Tag.where(name: names).select(:id))
      links.exclude(held_from_another(derived, source_id).exists).delete
    end

    # @param derived [Sequel::Dataset] derived_from links
    # @param source_id [Integer]
    # @return [Sequel::Dataset] rows for a link of node_tags whose tag another source of its node has
    def self.held_from_another(derived, source_id)
      link = Sequel[:node_tags]
      derived.exclude(to_node_id: source_id).where(from_node_id: link[:node_id])
             .join(link.as(:own), node_id: :to_node_id, deleted_at: nil, tag_id: link[:tag_id]).select(1)
    end
    private_class_method :held_from_another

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
