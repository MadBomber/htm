# frozen_string_literal: true

class HTM
  # How propositions get their source's tags when proposition.tag_mode is
  # inherit: no model is asked about them.
  #
  # The tags job and the propositions job of a node run in parallel, so both
  # call .to_propositions when they finish: whichever runs last finds both
  # the source's tags and the propositions. Repeating it changes nothing, and
  # a soft-deleted link is not put back.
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

      db[:node_tags].insert_conflict(target: %i[node_id tag_id]).returning(:id)
                    .insert(%i[node_id tag_id created_at], pairs).size
    end
  end
end
