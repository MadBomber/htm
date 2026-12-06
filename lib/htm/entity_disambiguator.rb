# frozen_string_literal: true

require_relative 'errors'
require_relative 'circuit_breaker'

class HTM
  # Entity Disambiguator - picks, among several known entities with similar
  # names, the one a mention in a text refers to.
  #
  # Only entity.resolution auto asks it, and only when pg_trgm found more
  # than one candidate (HTM::EntityResolver#fuzzy_match). The decision is
  # delegated to HTM.configuration.entity_disambiguator, called with
  #
  #   mention    - { name:, type:, surface_text: }
  #   context    - the text the mention was found in (may be empty)
  #   candidates - [{ id:, name:, type:, aliases:, description: }, ...]
  #
  # It answers with a candidate's id (an Integer, or text holding just the
  # id), a candidate's name, a candidate Hash, or nil / anything else for
  # "none of them, or not sure". The call goes through a circuit breaker
  # (entity_disambiguator). Whatever goes wrong counts as "not sure": the
  # caller then creates a new entity, and duplicates are left to the
  # entity_curator team, so an ambiguous name is never merged silently.
  #
  # @example
  #   HTM::EntityDisambiguator.choose(mention: { name: 'A. Chen', type: 'person', surface_text: 'A. Chen' },
  #                                   context: node.content, candidates: [alice, adam])
  #   # => alice, or nil
  #
  class EntityDisambiguator
    extend HTM::CircuitBreaker::Guarded

    # A reply that is just a candidate id: "42", "id 42", "[42]."
    ID_REPLY = /\A\W*(?:id\W*)?(\d+)\W*\z/i

    class << self
      # The candidate the mention refers to, as the configured disambiguator sees it
      #
      # @param mention [Hash] name:, type:, surface_text: of the mention
      # @param candidates [Array<HTM::Models::Entity>] the entities it may be
      # @param context [String, nil] the text the mention was found in
      # @return [HTM::Models::Entity, nil] one of the candidates; nil when the
      #   disambiguator names none of them, is unsure, fails, or its circuit is open
      #
      def choose(mention:, candidates:, context: nil)
        pick(ask(mention, context.to_s, candidates), candidates)
      rescue HTM::CircuitBreakerOpenError
        HTM.logger.warn "EntityDisambiguator: Circuit breaker open, #{mention[:name].inspect} is left unresolved"
        nil
      rescue HTM::EntityError
        nil
      end

      # The candidate an answer names
      #
      # @param answer [Integer, String, Hash, nil] what the disambiguator returned (a Hash names a candidate by id: or name:)
      # @param candidates [Array<HTM::Models::Entity>]
      # @return [HTM::Models::Entity, nil] nil unless the answer names exactly one of the candidates
      #
      def pick(answer, candidates)
        case answer
        when nil     then nil
        when Integer then candidates.find { it.id == answer }
        when String  then pick_text(answer.strip, candidates)
        when Hash    then pick(answer.transform_keys(&:to_s).values_at('id', 'name').compact.first, candidates)
        end
      end

      # The candidate a text answer names: by its name, else by an id that
      # is all the text holds
      #
      # @param text [String]
      # @param candidates [Array<HTM::Models::Entity>]
      # @return [HTM::Models::Entity, nil]
      #
      def pick_text(text, candidates)
        candidates.find { it.name.casecmp?(text) } || pick(text[ID_REPLY, 1]&.to_i, candidates)
      end

      # A candidate as the disambiguator is shown it
      #
      # @param entity [HTM::Models::Entity]
      # @return [Hash] id:, name:, type:, aliases:, description:
      #
      def describe(entity)
        { id: entity.id, name: entity.name, type: entity.entity_type, aliases: entity.aliases,
          description: entity.description }
      end

      private

      # Calls the configured disambiguator through the circuit breaker
      #
      # @raise [HTM::CircuitBreakerOpenError, HTM::EntityError]
      def ask(mention, context, candidates)
        failing_as(HTM::EntityError, 'Entity disambiguation failed') do
          shown = candidates.map { describe(it) }
          circuit_breaker.call { HTM.configuration.entity_disambiguator.call(mention, context, shown) }
        end
      end
    end
  end
end
