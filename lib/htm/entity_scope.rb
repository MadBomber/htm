# frozen_string_literal: true

class HTM
  # EntityScope's fields (the class is below)
  EntityScope = Data.define(:groups, :types, :refs, :match) do
    # @param groups [Array<Array<Integer>>]
    # @param types [Array<String>]
    # @param refs [Array] what a caller asked for, when the groups were looked up
    # @param match [Symbol] how the refs combine
    def initialize(groups:, types:, refs: [].freeze, match: :any) = super
  end

  # Which entities a search's nodes must mention: the entity part of
  # HTM::SearchFilters.
  #
  # groups holds one list of entity ids per requirement, and a node passes
  # when it mentions an entity from every list. Each list is a whole entity
  # family (the entity and everything merged into it), because a merge never
  # rewrites a mention. An empty list is an entity nobody knows: nothing
  # passes. types asks for a mention of any entity of those types. refs and
  # match are what the groups were looked up from: a name stands for the
  # entities of the types asked for, so other types make other groups.
  #
  # @example
  #   scope = HTM::EntityScope.build(entities: ['Globex', 'Acme Corp'], entity_match: :all)
  #   scope.conditions('n.id') # => ["EXISTS (...)", "EXISTS (...)"]
  #
  class EntityScope
    # How several entities combine: a node mentions any of them, or all
    MATCHES = %i[any all].freeze
    # A type as it may appear in SQL: letters, digits and underscores
    TYPE_FORMAT = /\A[\p{L}\p{N}_]+\z/

    # A node mentions one of the entities %<ids>s lists
    MENTION_SQL = 'EXISTS (SELECT 1 FROM node_entities fne WHERE fne.node_id = %<node_id>s AND fne.entity_id IN (%<ids>s))'

    # Ids of the entities of the types %<types>s lists, with everything merged into them
    TYPE_IDS_SQL = <<~SQL.tr("\n", ' ').strip
      WITH RECURSIVE typed(id) AS (
      SELECT id FROM entities WHERE entity_type IN (%<types>s) AND merged_into_id IS NULL AND deleted_at IS NULL AND %<namespace>s
      UNION
      SELECT e.id FROM entities e JOIN typed t ON e.merged_into_id = t.id WHERE e.deleted_at IS NULL
      ) SELECT id FROM typed
    SQL

    # The scope that keeps every node
    NONE = new(groups: [].freeze, types: [].freeze)

    class << self
      # @param entity [HTM::Models::Entity, Integer, String, nil] one entity: a name, an alias, an id or the record
      # @param entities [Array, nil] several of them
      # @param entity_match [Symbol, String] :any (default) or :all of the entities
      # @param entity_type [String, Symbol, Array, nil] type(s) a mentioned entity must have;
      #   names are looked up among these types only
      # @return [EntityScope]
      # @raise [HTM::ValidationError] for an unknown match mode or a malformed type
      def build(entity: nil, entities: nil, entity_match: :any, entity_type: nil)
        match = match!(entity_match)
        types = types!(entity_type)
        refs  = [entity, entities].flatten.compact
        return NONE if refs.empty? && types.empty?

        families = refs.map { family(it, types) }
        new(groups: match == :all ? families : united(families), types:, refs:, match:)
      end

      # @param value [Symbol, String, nil] :any or :all (nil is :any)
      # @param name [String] argument name for the error message
      # @return [Symbol]
      # @raise [HTM::ValidationError] for anything else
      def match!(value, name = 'entity_match')
        match = (value || :any).to_s.strip.downcase.to_sym
        return match if MATCHES.include?(match)

        raise HTM::ValidationError, "#{name} must be one of: #{MATCHES.join(', ')} (got #{value.inspect})"
      end

      # @param value [String, Symbol, Array, nil] entity type(s); a String may list several, comma-separated
      # @return [Array<String>] normalized, distinct; empty for no type filter
      # @raise [HTM::ValidationError] for a type that is not letters, digits and underscores
      def types!(value)
        types = HTM::Config::Readers.type_list(value)
        invalid = types.grep_v(TYPE_FORMAT)
        return types if invalid.empty?

        raise HTM::ValidationError, "entity_type must be letters, digits and underscores (got #{invalid.map(&:inspect).join(', ')})"
      end

      # Ids of the family of every entity +ref+ stands for; empty when unknown
      #
      # @param ref [HTM::Models::Entity, Integer, String] see HTM::EntityLookup.candidates
      # @param types [Array<String>] types a name is looked up in (empty for all)
      # @return [Array<Integer>]
      def family(ref, types)
        found = HTM::EntityLookup.candidates(ref, type: types.empty? ? nil : types)
        HTM::Models::Entity.family_ids_for(found.map(&:id))
      end

      # @param families [Array<Array<Integer>>] one family per entity asked for
      # @return [Array<Array<Integer>>] one requirement, any of them: their union; none for no families
      def united(families) = families.empty? ? [] : [families.flatten.uniq.sort]
    end

    # @param types [Array<String>]
    # @return [EntityScope] what the same entities are when they are looked up among other types
    def of_types(types) = self.class.build(entities: refs, entity_match: match, entity_type: types)

    # @return [EntityScope] this scope asking for no entity, only for its types
    def without_entities = self.class.build(entity_type: types)

    # @return [Boolean] true when an entity was asked for by name, so that the types decide which it is
    def named? = refs.any? { it.is_a?(String) || it.is_a?(Symbol) }

    # @return [Boolean] true when the scope filters nothing
    def none? = groups.empty? && types.empty?

    # @return [String] SQL for the ids of the current namespace's entities of these types
    def type_ids
      format(TYPE_IDS_SQL, types: types.map { HTM.db.literal(it) }.join(', '), namespace: HTM::Namespace.sql('entities'))
    end

    # SQL conditions to AND into a WHERE clause
    #
    # @param node_id [String] the node id column, qualified ("nodes.id", "n.id"): a bare "id" would
    #   read node_entities.id inside the subquery
    # @return [Array<String>]
    def conditions(node_id)
      id_lists = groups.map { it.join(', ') }
      id_lists << type_ids if types.any?
      id_lists.map { it.empty? ? 'FALSE' : format(MENTION_SQL, node_id:, ids: it) }
    end

    # @return [Array] values identifying the scope in a cache key
    def cache_key = [groups, types]

    # @return [Array] values identifying what the scope was looked up from: a
    #   name and an id with the same groups differ once other types are asked for
    def asked = [match, refs.map { it.is_a?(HTM::Models::Entity) ? it.id : it }]
  end
end
