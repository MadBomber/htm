# frozen_string_literal: true

class HTM
  module Domain
    # One domain profile, as its YAML file states it
    #
    # name               - what domain.profiles calls it
    # description        - one line for people
    # describe_in_prompt - whether the entity prompt explains its types
    # entity_types       - Array of TypeDef
    # predicates         - Array of PredicateDef
    # tag_vocabulary     - TagSource its tags come from, or nil
    # authorities        - AuthoritySource its entities are looked up in, in order
    # frontmatter        - FrontmatterRule of each frontmatter key it reads
    # annotator          - AnnotatorSource its documents are looked up in, or nil
    Profile = Data.define(:name, :description, :describe_in_prompt, :entity_types, :predicates,
                          :tag_vocabulary, :authorities, :frontmatter, :annotator) do
      # @param data [Object] the parsed profile file
      # @param source [String] where it came from, for the error message
      # @return [Profile]
      # @raise [HTM::DomainError] listing every problem when it is not a usable profile
      def self.from(data, source: 'profile')
        errors = Checks.errors(data)
        raise HTM::DomainError, "Invalid domain profile #{source}: #{errors.join('; ')}" if errors.any?

        new(name: data['name'], description: data['description'], describe_in_prompt: data.fetch('describe_in_prompt', true),
            **definitions(data), **sources(data))
      end

      # @param data [Hash] a checked profile file
      # @return [Hash] what the profile defines itself
      def self.definitions(data)
        types, predicates = data.values_at('entity_types', 'predicates').map { Array(it) }
        { entity_types: types.map { TypeDef.from(it) }, predicates: predicates.map { PredicateDef.from(it) } }
      end

      # @param data [Hash] a checked profile file
      # @return [Hash] where tags, entities and annotations are taken from
      def self.sources(data)
        { tag_vocabulary: TagSource.from(data['tag_vocabulary']),
          authorities: Array(data['authorities']).map { AuthoritySource.from(it) },
          frontmatter: FrontmatterRule.all(data['frontmatter']), annotator: AnnotatorSource.from(data['annotator']) }
      end

      # @param type [String] an entity type
      # @return [Boolean] whether the profile defines it
      def type?(type) = entity_types.any? { it.name == type }

      # A profile is found by its file's name, so the two must agree
      #
      # @param file [String]
      # @return [void]
      # @raise [HTM::DomainError]
      def check_name!(file)
        return if name == File.basename(file, '.*')

        raise HTM::DomainError, "Domain profile #{file} calls itself #{name.inspect}; name the file #{name}.yml"
      end
    end
  end
end
