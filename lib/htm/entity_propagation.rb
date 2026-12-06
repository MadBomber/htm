# frozen_string_literal: true

require_relative 'entity_text'

class HTM
  # Entity Propagation - how propositions get their entities.
  #
  # A proposition never gets an LLM entity call. It inherits from the node
  # it was extracted from: an entity the source mentions is linked to the
  # proposition when one of the entity's names (its canonical name, an
  # alias, or a text the source wrote it as) appears in the proposition's
  # text as a whole word, whatever the case. Plain string matching, no LLM.
  #
  # The entities job and the propositions job of a node run in parallel, so
  # both call .to_propositions when they finish: whichever runs last finds
  # both the source's mentions and the propositions. Repeating it changes
  # nothing (mentions are unique per node, entity and surface text).
  #
  # @example
  #   HTM::EntityPropagation.to_propositions(source_node)  # => 3 (mentions linked)
  #
  module EntityPropagation
    # An entity a source node mentions: the names it goes by, and the
    # highest confidence the source gave it
    Candidate = Data.define(:entity_id, :names, :confidence)

    class << self
      # Link the entities of a source node to the propositions derived from
      # it that name them
      #
      # @param source [HTM::Models::Node] a node with propositions (derived_from links)
      # @return [Integer] mentions found in its propositions
      #
      def to_propositions(source)
        source_ids = [source.id]
        candidates = candidates_for(source_ids)
        return 0 if candidates.empty?

        HTM::Models::Node.extracted_propositions.from_sources(source_ids).all.sum { link_matches(it, candidates).size }
      end

      # Link to one proposition the entities of the nodes it was derived from
      #
      # @param proposition [HTM::Models::Node]
      # @return [Array<HTM::Models::NodeEntity>] the mentions found in it
      #
      def inherit(proposition)
        link_matches(proposition, candidates_for(source_ids(proposition)))
      end

      # Take an entity back from the propositions of a source node: the
      # mentions of it (under any name, its whole family) that they
      # inherited go, except on a proposition another of its sources still
      # gives the entity to. The source's own mentions are the caller's.
      #
      # @param source_id [Integer] the node the entity is being removed from
      # @param entity [HTM::Models::Entity, Integer] the entity
      # @return [Integer] mentions removed from propositions
      #
      def retract(source_id, entity)
        mentions = HTM::Models::NodeEntity.for_entities(entity)
        mentions.where(node_id: HTM::Models::NodeLink.proposition_ids.where(to_node_id: source_id))
                .exclude(node_id: given_elsewhere(mentions, source_id)).delete
      end

      # The nodes derived from a node, other than +source_id+, that one of
      # the mentions is on: they still have the entity from that source
      #
      # @param mentions [Sequel::Dataset] node_entities rows of one entity's family
      # @param source_id [Integer] the source that no longer counts
      # @return [Sequel::Dataset] their ids (from_node_id)
      #
      def given_elsewhere(mentions, source_id)
        HTM::Models::NodeLink.of_kind(:derived_from).where(to_node_id: mentions.select(:node_id))
                             .exclude(to_node_id: source_id).select(:from_node_id)
      end

      # Ids of the nodes a node was derived from
      #
      # @param node [HTM::Models::Node]
      # @return [Array<Integer>]
      #
      def source_ids(node)
        HTM::Models::NodeLink.of_kind(:derived_from).where(from_node_id: node.id).select_map(:to_node_id)
      end

      # The entities the given nodes mention, with every name each goes by
      #
      # @param node_ids [Array<Integer>] source node ids
      # @return [Array<Candidate>]
      #
      def candidates_for(node_ids)
        mentions = HTM::Models::NodeEntity.where(node_id: node_ids).all.group_by(&:entity_id)
        return [] if mentions.empty?

        names = known_names(mentions.keys)
        mentions.map { |entity_id, rows| candidate(entity_id, names.fetch(entity_id, []), rows) }
      end

      # One entity as a source mentions it
      #
      # @param entity_id [Integer]
      # @param names [Array<String>] the entity's name and aliases
      # @param rows [Array<HTM::Models::NodeEntity>] the source's mentions of it
      # @return [Candidate]
      #
      def candidate(entity_id, names, rows)
        Candidate.new(entity_id:, names: (names + rows.map(&:surface_text)).uniq,
                      confidence: rows.filter_map(&:confidence).max)
      end

      # The name and aliases of each entity
      #
      # @param entity_ids [Array<Integer>]
      # @return [Hash{Integer => Array<String>}]
      #
      def known_names(entity_ids)
        names = HTM::Models::Entity.with_deleted.where(id: entity_ids).select_hash_groups(:id, :name)
        HTM::Models::EntityAlias.where(entity_id: entity_ids).select_hash_groups(:entity_id, :alias)
                                .each { |entity_id, aliases| (names[entity_id] ||= []).concat(aliases) }
        names
      end

      # Record a mention on a node for every candidate entity its content names
      #
      # @param node [HTM::Models::Node]
      # @param candidates [Array<Candidate>]
      # @return [Array<HTM::Models::NodeEntity>]
      #
      def link_matches(node, candidates)
        content = node.content
        candidates.filter_map do |candidate|
          found = HTM::EntityText.find_name(content, candidate.names) or next
          HTM::Models::NodeEntity.link(node_id: node.id, entity_id: candidate.entity_id,
                                       confidence: candidate.confidence, **found)
        end
      end
    end
  end
end
