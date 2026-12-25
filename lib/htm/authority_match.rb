# frozen_string_literal: true

require_relative 'authority'

class HTM
  # What the entity authorities know about one mention: the records its name
  # can only mean, the entity that already has one of them, and what to teach
  # an entity from them. Asks nothing when no active profile lists an
  # authority for the type.
  class AuthorityMatch
    # @return [String] the entity type asked about
    attr_reader :type

    # @param names [Array<String>] the mention's canonical name, then the text as written
    # @param type [String] a normalized entity type
    def initialize(names, type:)
      @names = names.uniq
      @type  = type
    end

    # @return [Array<Models::AuthorityRecord>] of the first of the names an authority
    #   knows, one per authority at most
    def records
      @records ||= @names.lazy.map { Authority.records(it, type:) }.find(&:any?) || []
    end

    # @return [Boolean] whether an authority says what the name means
    def any? = records.any?

    # @return [String, nil] the approved name in the first authority that knows the mention
    def approved_name = records.first&.name

    # The entity row that has one of the records' identifiers, else the one
    # with the approved name, unless that is known to be a different thing
    #
    # @return [Models::Entity, nil]
    def entity
      identified = records.lazy.filter_map { Models::Entity.with_identifier(it.external_id).order(:id).first }.first
      identified || named
    end

    # Give an entity the identifiers of the records, and the names that can
    # only mean them as aliases. An entity whose name the records do not have
    # is something else that only shares an alias with them; one that has an
    # identifier of an authority keeps it.
    #
    # @param entity [Models::Entity]
    # @return [void]
    def teach(entity)
      return unless about?(entity)

      entity_id = entity.id
      known     = identifiers(entity_id)
      records.reject { known.key?(it.authority) }.each do |record|
        Models::EntityIdentifier.record(entity_id:, **record.values.slice(:authority, :external_id))
        record.own_names.each { entity.learn_alias(it) }
      end
    end

    private

    # @return [Models::Entity, nil]
    def named
      found = Models::Entity.matched(approved_name, type:) if any?
      return unless found

      known = identifiers(found.id)
      found unless records.any? { known.key?(it.authority) }
    end

    # @return [Hash{String => Array<String>}] authority => the entity's identifiers
    def identifiers(entity_id) = Models::EntityIdentifier.by_entity([entity_id]).fetch(entity_id, {})

    # @return [Boolean]
    def about?(entity)
      name = Domain::Slug.fold(entity.name)
      records.any? { it.folded.include?(name) }
    end
  end
end
