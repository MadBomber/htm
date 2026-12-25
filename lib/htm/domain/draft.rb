# frozen_string_literal: true

require 'yaml'

class HTM
  module Domain
    # Writes the types and predicates of a published schema as a profile file
    # for a person to cut down. A draft activates nothing.
    module Draft
      HEADER = <<~TEXT
        # Draft domain profile: %<types>d entity types and %<predicates>d predicates from %<source>s.
        #
        # This is raw material, not a profile to activate. Keep about 20 entity
        # types and 30 predicates at most, write the descriptions for the
        # extraction model, and fill in every empty subject and object list (the
        # source does not say what those predicates accept). Then check it with
        # HTM::Domain.validate.
      TEXT
      # Longer descriptions are cut at a sentence or word
      MAX_DESCRIPTION = 200

      module_function

      # @param records [Enumerable<TypeDef, PredicateDef>]
      # @param name [String] the profile's name
      # @param source [String] what the records came from, for the heading
      # @return [String] YAML
      def yaml(records, name:, source:)
        types, predicates = records.partition { it.is_a?(TypeDef) }.map { |defs| defs.uniq(&:name).reject { it.name.empty? } }
        content = { 'name' => name, 'description' => "Draft from #{source}",
                    'entity_types' => types.map { type_entry(it) }, 'predicates' => predicates.map { predicate_entry(it) } }
        format(HEADER, types: types.size, predicates: predicates.size, source:) + YAML.dump(content, line_width: 120)
      end

      # @param type [TypeDef]
      # @return [Hash]
      def type_entry(type)
        { 'name' => type.name, 'description' => shorten(type.description), 'same_as' => same_as(type) }.compact
      end

      # @param predicate [PredicateDef]
      # @return [Hash] its signatures joined into one subject and one object list
      def predicate_entry(predicate)
        signatures = predicate.signatures
        { 'name' => predicate.name, 'subject' => signatures.flat_map(&:subject).uniq, 'object' => signatures.flat_map(&:object).uniq,
          'description' => shorten(predicate.description), 'same_as' => same_as(predicate) }.compact
      end

      # @param definition [TypeDef, PredicateDef]
      # @return [String, Array<String>, nil]
      def same_as(definition)
        terms = definition.same_as
        terms.size > 1 ? terms : terms.first
      end

      # @param text [String, nil]
      # @return [String, nil] on one line, its first sentence when it is long
      def shorten(text)
        line = text.to_s.split.join(' ')
        return if line.empty?
        return line if line.length <= MAX_DESCRIPTION

        line[/\A.{20,#{MAX_DESCRIPTION}}?\.(?=\s)/o] || "#{line[0, MAX_DESCRIPTION].sub(/\s+\S*\z/, '')}..."
      end
    end
  end
end
