# frozen_string_literal: true

require 'forwardable'

require_relative 'errors'
require_relative 'entity_text'
require_relative 'authority_match'
require_relative 'entity_service'
require_relative 'entity_disambiguator'

class HTM
  # Entity Resolver - decides which entity a name stands for, and records
  # the mentions that link nodes to entities.
  #
  # A name is resolved in layers; only the fourth asks an LLM:
  #
  # 1. an entity of that type with that name, or a merged entity's name or
  #    an alias leading to one (HTM::Models::Entity.lookup)
  # 2. only when an active domain profile lists an entity authority for the
  #    type and it knows what the name means: the entity with that
  #    identifier or approved name, else a new one with both
  #    (HTM::AuthorityMatch). Similar names are then not looked at: GATA2 is
  #    not GATA1.
  # 3. only when entity.resolution is fuzzy or auto: the one entity of that
  #    type whose name or alias is similar enough (pg_trgm, #fuzzy_match)
  # 4. only when entity.resolution is auto and several entities are similar
  #    enough: the one HTM::EntityDisambiguator picks, given the text the
  #    name was found in
  # 5. otherwise a new entity
  #
  # An ambiguous name (several entities it could stand for) is never merged
  # silently: unless the disambiguator names one of them it gets a new
  # entity, and duplicates are left to be merged later, reversibly
  # (HTM::Models::Entity#merge_into!, the entity_curator robot team).
  #
  # @example Link a node to an entity (the usual entry point)
  #   HTM::EntityResolver.link(node, name: 'Alice Chen', type: :person, surface_text: 'Dr. Chen')
  #
  # @example Resolve a name, or look at its near-duplicates
  #   HTM::EntityResolver.resolve(name: 'Alice Chen', type: :person)       # => Entity (found or created)
  #   HTM::EntityResolver.new(name: 'Alice Chenn', type: :person).fuzzy_candidates
  #
  class EntityResolver
    # entity.resolution values that consult #fuzzy_candidates
    FUZZY_MODES = %i[fuzzy auto].freeze

    extend Forwardable

    # type: the normalized entity type
    def_delegator :@authority, :type

    class << self
      # Record that a node mentions an entity, resolving (or creating) the
      # entity first. Idempotent: linking the same node, entity and surface
      # text again returns the mention already stored.
      #
      # @param node [HTM::Models::Node, Integer] the node, or its id
      # @param name [String] the entity's canonical name
      # @param type [String, Symbol] one of the configured entity types
      # @param surface_text [String, nil] the entity as written in the node
      #   (default: name); recorded as an alias when it differs from the name
      # @param details [Hash] confidence: (0.0-1.0), role:, start_offset:,
      #   end_offset:. Offsets left out are found by locating the surface
      #   text in the node's content.
      # @return [HTM::Models::NodeEntity]
      # @raise [HTM::EntityError] for a blank name or a type that is not configured
      # @raise [HTM::NotFoundError] when the node does not exist
      # @raise [ArgumentError] for an unknown detail
      #
      def link(node, name:, type:, surface_text: nil, **details)
        new(name:, type:, surface_text:).link_to(node_for(node), **details)
      end

      # Link every mention HTM::EntityService.extract returned to a node
      #
      # @param node [HTM::Models::Node, Integer]
      # @param mentions [Array<Hash>] { text:, type:, canonical_name:, confidence:, start_offset:, end_offset:, identifiers: }
      # @return [Array<HTM::Models::NodeEntity>]
      #
      def link_mentions(node, mentions)
        node = node_for(node)
        linking = lambda do |mention|
          canonical_name, type, text, identifiers = mention.values_at(:canonical_name, :type, :text, :identifiers)
          new(name: canonical_name, type:, surface_text: text, identifiers:)
            .link_to(node, **mention.slice(*HTM::Models::NodeEntity::DETAILS))
        end
        HTM::Domain::Assignments.keep { mentions.map(&linking) }
      end

      # The entity a name stands for, created when there is none (see #entity)
      #
      # @param reference [Hash] name:, type: and optionally surface_text: and context:, as for .new
      # @return [HTM::Models::Entity] never a merged one; the row a mention
      #   is written against is the resolver's #owner
      # @raise [HTM::EntityError] for a blank name or a type that is not configured
      #
      def resolve(**reference) = new(**reference).entity

      # The node itself, or the active node with that id
      #
      # @param node [HTM::Models::Node, Integer]
      # @return [HTM::Models::Node]
      # @raise [HTM::NotFoundError] when there is no such node
      #
      def node_for(node)
        return node if node.is_a?(HTM::Models::Node)

        HTM::Models::Node.first(id: node) or raise HTM::NotFoundError, "Node not found: #{node}"
      end
    end

    # @return [String] the normalized canonical name
    attr_reader :name
    # @return [String] the entity as written (the name when no surface text was given)
    attr_reader :surface_text
    # @return [String, nil] the text the name was found in, shown to the disambiguator
    attr_reader :context

    # @param name [String] the entity's canonical name
    # @param type [String, Symbol] one of the configured entity types
    # @param surface_text [String, nil] the entity as written (default: name)
    # @param context [String, nil] the text the name was found in; #link_to
    #   supplies the node's content when none is given
    # @param identifiers [Hash{String => String}, nil] authority => the entity's identifier in
    #   it, when whoever found the mention knows it: an entity that has one is the entity
    # @raise [HTM::EntityError] for an unusable name or a type that is not configured
    #
    def initialize(name:, type:, surface_text: nil, context: nil, identifiers: nil)
      @name = HTM::EntityText.normalize_name(name)
      surface = HTM::EntityText.normalize_name(surface_text)
      @surface_text = surface.empty? ? @name : surface
      @context = context
      @authority = HTM::AuthorityMatch.new([@name, @surface_text], type: HTM::EntityText.normalize_type(type),
identifiers: identifiers.to_h)
      validate!
    end

    # The entity the name stands for, created when there is none (see #owner)
    #
    # @return [HTM::Models::Entity] never a merged one
    #
    def entity = owner.canonical

    # The entity row the mention and its aliases are written against,
    # created when the name stands for no entity. It is #entity, unless the
    # name or the surface text is a merged entity's own name or alias: then
    # it is that merged entity, so that undoing the merge
    # (HTM::Models::Entity#unmerge!) gives it back everything that is its
    # own. Readers cover an entity's whole family, so while the merge stands
    # nothing differs. The surface text, and the name itself when it led to
    # an entity called something else, are recorded as the owner's aliases,
    # except a text that is another entity's name. An authority that knows
    # the name adds its identifier and its unambiguous synonyms.
    #
    # @return [HTM::Models::Entity]
    #
    def owner
      @owner ||= (matched || create).tap do |found|
        [name, surface_text].each { found.learn_alias(it) }
        @authority.teach(found)
      end
    end

    # The existing entity the name stands for, without creating one
    #
    # @return [HTM::Models::Entity, nil]
    #
    def find = matched&.canonical

    # The existing entity row the name leads to (see #owner), without
    # creating one: the row the name matches, or the one the surface text
    # matches when both stand for the same entity (the text as written says
    # best whose mention it is); failing a match, the one an authority means, or the fuzzy one
    #
    # @return [HTM::Models::Entity, nil]
    #
    def matched
      model   = HTM::Models::Entity
      by_name = @authority.identified || @authority.compatible(model.matched(name, type:))
      by_name ||= (@authority.any? ? @authority.entity : fuzzy_match) or return nil
      by_text = model.matched(surface_text, type:)
      by_text && by_text.canonical.id == by_name.canonical.id ? by_text : by_name
    end

    # The entity similar enough to the name, when fuzzy resolution is on:
    # the only candidate, or with resolution auto the one of several that
    # the disambiguator picks
    #
    # @param mode [Symbol] entity.resolution: :exact never matches
    # @return [HTM::Models::Entity, nil] nil when resolution is exact, when
    #   nothing is similar enough, or when more than one entity is (ambiguous)
    #   and no disambiguator settles it
    #
    def fuzzy_match(mode: HTM.config.entity_resolution)
      return nil unless FUZZY_MODES.include?(mode)

      candidates = fuzzy_candidates
      return candidates.first if candidates.size < 2

      disambiguate(candidates) if mode == :auto
    end

    # The one of several candidates the name refers to, as the configured
    # disambiguator (an LLM by default) reads it in #context
    #
    # @param candidates [Array<HTM::Models::Entity>]
    # @return [HTM::Models::Entity, nil] nil when it names none of them, is unsure or fails
    #
    def disambiguate(candidates)
      HTM::EntityDisambiguator.choose(mention: { name:, type:, surface_text: }, context:, candidates:)
    end

    # Canonical entities of the type whose name or alias resembles the name
    # (pg_trgm similarity). This is the seam for anything that settles
    # near-duplicates: the resolver itself uses it only through
    # #fuzzy_match, and only when exactly one candidate comes back.
    #
    # @param min_similarity [Float] 0.0-1.0 (default: entity.fuzzy_threshold)
    # @return [Array<HTM::Models::Entity>] distinct, each standing for itself, ordered by id
    #
    def fuzzy_candidates(min_similarity: HTM.config.entity_fuzzy_threshold)
      HTM::Models::Entity.similar_to(name, type:, min_similarity:)
    end

    # Record that +node+ mentions the entity as the surface text. The
    # node's content is the context the name is resolved in, unless the
    # resolver was given one.
    #
    # @param node [HTM::Models::Node]
    # @param details [Hash] confidence:, role:, start_offset:, end_offset:
    #   (nil values are ignored; offsets left out are located in the content)
    # @return [HTM::Models::NodeEntity]
    #
    def link_to(node, **details)
      content = node.content
      @context ||= content
      offsets = HTM::EntityText.locate(content, surface_text)
      HTM::Models::NodeEntity.link(node_id: node.id, entity_id: owner.id, surface_text:,
                                   **offsets, **details.compact)
    end

    private

    # @raise [HTM::EntityError] for an unusable name or a type that is not configured
    def validate!
      service = HTM::EntityService
      problem, text = [[service.name_problem(name), name], [service.length_problem(surface_text), surface_text]].find(&:first)
      raise HTM::EntityError, "#{problem}: #{text[0, 60].inspect}" if problem
      raise HTM::EntityError, "Unknown entity type #{type.inspect}" unless service.known_type?(type)
    end

    # Create the entity, under its approved name when an authority has one;
    # when another process created it first (the unique index on type and
    # lower(name) refuses a second one), use that one
    def create
      model = HTM::Models::Entity
      label = @authority.approved_name || name
      model.db.transaction(savepoint: true) { model.create(name: label, entity_type: type) }
    rescue Sequel::UniqueConstraintViolation
      model.canonical.of_type(type).named(label).first or raise
    end
  end
end
