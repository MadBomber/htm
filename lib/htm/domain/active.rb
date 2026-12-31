# frozen_string_literal: true

class HTM
  module Domain
    # Several profiles read as one
    #
    # The same name in two profiles means the same thing: the first
    # profile's description wins, and a predicate accepts what it accepts in
    # either. There is no type hierarchy, so a predicate accepts exactly the
    # types it lists.
    class Active
      # @return [Array<Profile>]
      attr_reader :profiles
      # @return [Array<TypeDef>] in profile order, each name once
      attr_reader :entity_types

      # @param profiles [Array<Profile>] in order of precedence
      def initialize(profiles)
        @profiles     = profiles.freeze
        @entity_types = profiles.flat_map(&:entity_types).uniq(&:name).freeze
        @predicates   = profiles.flat_map(&:predicates).group_by(&:name).transform_values { it.reduce(:merge) }.freeze
      end

      # @return [Array<String>] the profiles' names, in order
      def names = profiles.map(&:name)

      # @return [Array<TagSource>] the profiles' tag vocabularies, each name once
      def tag_sources = profiles.filter_map(&:tag_vocabulary).uniq(&:name)

      # @param type [String] an entity type
      # @return [Array<AuthoritySource>] the authorities of the profiles that define it, each name once
      def authority_sources(type) = profiles.select { it.type?(type) }.flat_map(&:authorities).uniq(&:name)

      # @return [Array<FrontmatterRule>] the frontmatter keys any profile reads
      def frontmatter = profiles.flat_map(&:frontmatter).uniq

      # @return [Array<AnnotatorSource>] in profile order, each name once
      def annotators = profiles.filter_map(&:annotator).uniq(&:name)

      # @return [Array<String>]
      def type_names = entity_types.map(&:name)

      # @return [Array<PredicateDef>] in profile order, each name once
      def predicates = @predicates.values

      # @param name [String, Symbol]
      # @return [PredicateDef, nil]
      def predicate(name) = @predicates[name.to_s]

      # Whether an entity of one type may stand in a relation to one of another
      #
      # @param subject_type [String, Symbol]
      # @param predicate [String, Symbol]
      # @param object_type [String, Symbol]
      # @return [Boolean] false for a predicate no active profile has
      def allows?(subject_type, predicate, object_type)
        predicate(predicate)&.allows?(subject_type.to_s, object_type.to_s) || false
      end

      # The types the entity prompt explains: those of every profile that
      # does not turn describe_in_prompt off, when they have a description
      #
      # @return [Array<TypeDef>]
      def described_types
        silent = profiles.reject(&:describe_in_prompt).flat_map(&:entity_types)
        entity_types.reject { silent.include?(it) || it.description.nil? }
      end
    end
  end
end
