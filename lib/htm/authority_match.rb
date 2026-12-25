# frozen_string_literal: true

require_relative 'authority'

class HTM
  # What the entity authorities know about one mention: the records its
  # identifiers, or else its name, can only mean, the entity that already has one of them, and what to teach
  # an entity from them. Asks nothing when no active profile lists an
  # authority for the type.
  class AuthorityMatch
    # @return [String] the entity type asked about
    attr_reader :type

    # @param names [Array<String>] the mention's canonical name, then the text as written
    # @param type [String] a normalized entity type
    # @param identifiers [Hash{String => String}] authority => identifier, when the mention came with them
    def initialize(names, type:, identifiers: {})
      @names       = names.uniq
      @type        = type
      @identifiers = identifiers
    end

    # @return [Array<Models::AuthorityRecord>] of the mention's identifiers, else of the
    #   first of its names an authority knows, one per authority at most
    def records = @records ||= identified_records || named_records

    # @return [Boolean] whether an authority says what the name means
    def any? = records.any?

    # @return [String, nil] the approved name in the first authority that knows the mention
    def approved_name = records.first&.name

    # @return [Models::Entity, nil] the entity row that has an identifier the mention came with
    def identified = with_identifier(@identifiers.values)

    # @param entity [Models::Entity, nil]
    # @return [Models::Entity, nil] the entity, unless an authority calls it something
    #   else than the identifier the mention came with
    def compatible(entity)
      return entity unless entity && @identifiers.any?

      known = identifiers(entity.id)
      entity if @identifiers.all? { |authority, external_id| known.fetch(authority, [external_id]).include?(external_id) }
    end

    # The entity row that has one of the records' identifiers, else the one
    # with the approved name, unless that is known to be a different thing
    #
    # @return [Models::Entity, nil]
    def entity = with_identifier(records.map(&:external_id)) || named

    # Give an entity the mention's own identifiers, those of the records, and the names that can
    # only mean them as aliases. An entity whose name the records do not have
    # is something else that only shares an alias with them; one that has an
    # identifier of an authority keeps it.
    #
    # @param entity [Models::Entity]
    # @return [void]
    def teach(entity)
      return unless @identifiers.any? || about?(entity)

      entity_id = entity.id
      known     = identifiers(entity_id)
      added     = records.reject { known.key?(it.authority) }
      added.to_h { it.values.values_at(:authority, :external_id) }.merge(@identifiers.except(*known.keys)).each do |authority, external_id|
        Models::EntityIdentifier.record(entity_id:, authority:, external_id:)
      end
      added.flat_map(&:own_names).each { entity.learn_alias(it) }
    end

    private

    # @return [Array<Models::AuthorityRecord>, nil] nil when the mention's identifiers are of no authority asked about the type
    def identified_records
      found = Authority.identified(@identifiers.values, type:)
      found if found.any?
    end

    # @return [Array<Models::AuthorityRecord>]
    def named_records = @names.lazy.map { Authority.records(it, type:) }.find(&:any?) || []

    # @param external_ids [Array<String>]
    # @return [Models::Entity, nil] no query for none
    def with_identifier(external_ids)
      external_ids.lazy.filter_map { Models::Entity.of_type(type).with_identifier(it).order(:id).first }.first
    end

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
