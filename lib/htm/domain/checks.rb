# frozen_string_literal: true

require_relative 'values'

class HTM
  module Domain
    # Finds what is wrong with the contents of a profile file, so that a
    # mistyped key or type name is reported and not silently ignored
    module Checks
      # What HTM::Domain.validate returns
      #
      # errors   - problems that keep the profile from loading
      # warnings - more entries than a small extraction model copes with
      Report = Data.define(:errors, :warnings) do
        # @return [Boolean]
        def ok? = errors.empty?
      end

      # The keys of a profile, an entity type and a predicate => the Values check of each
      PROFILE_KEYS = {
        'name' => :name?, 'description' => :text?, 'describe_in_prompt' => :flag?, 'entity_types' => :entries?,
        'predicates' => :entries?, 'tag_vocabulary' => :tag_source?, 'authorities' => :authorities?,
        'frontmatter' => :frontmatter?, 'annotator' => :annotator?
      }.freeze
      TYPE_KEYS = { 'name' => :term?, 'description' => :text?, 'same_as' => :texts? }.freeze
      PREDICATE_KEYS = { **TYPE_KEYS, 'subject' => :terms?, 'object' => :terms? }.freeze

      # Sizes a profile should stay under (a guideline, see ADR-022)
      GUIDELINES = { 'entity_types' => 20, 'predicates' => 30 }.freeze

      module_function

      # @param data [Object] the parsed profile file
      # @return [Report]
      def report(data)
        found = errors(data)
        Report.new(errors: found, warnings: found.empty? ? warnings(data) : [])
      end

      # @param data [Object] the parsed profile file
      # @return [Array<String>] every problem; [] for a usable profile
      def errors(data)
        return ['a profile is a mapping with a name and entity_types'] unless data.is_a?(Hash)

        found = key_errors(data, PROFILE_KEYS, 'profile')
        found.empty? ? entry_errors(data) : found
      end

      # @param data [Hash] a profile without errors
      # @return [Array<String>]
      def warnings(data)
        GUIDELINES.filter_map do |key, most|
          count = Array(data[key]).size
          "#{count} #{key}: a small extraction model copes with about #{most}" if count > most
        end
      end

      # Unknown keys, and keys whose value is missing or of the wrong kind
      #
      # @param entry [Hash]
      # @param checks [Hash{String => Symbol}] the known keys with the Values check of each
      # @param owner [String] what the entry is, for the message
      # @return [Array<String>]
      def key_errors(entry, checks, owner)
        known    = checks.keys
        unknown  = (entry.keys - known).map { "unknown key #{it.inspect} (known: #{known.join(', ')})" }
        unusable = checks.filter_map { |key, check| value_error(entry, key) unless Values.public_send(check, entry[key]) }
        (unknown + unusable).map { "#{owner}: #{it}" }
      end

      # @param entry [Hash]
      # @param key [String] a key whose value cannot be used
      # @return [String]
      def value_error(entry, key) = entry.key?(key) ? "unusable #{key} #{entry[key].inspect}" : "#{key} is missing"

      # Problems inside the entity types and the predicates
      #
      # @param data [Hash]
      # @return [Array<String>]
      def entry_errors(data)
        types, predicates = data.values_at('entity_types', 'predicates').map { Array(it) }
        list_errors(types, TYPE_KEYS, 'entity type') + list_errors(predicates, PREDICATE_KEYS, 'predicate') +
          reference_errors(predicates, types.map { it['name'] })
      end

      # @param entries [Array<Hash>]
      # @param checks [Hash{String => Symbol}]
      # @param kind [String]
      # @return [Array<String>] each entry's key errors, and the names used twice
      def list_errors(entries, checks, kind)
        labels   = entries.map { "#{kind} #{it['name'].inspect}" }
        repeated = labels.tally.select { |_, count| count > 1 }.keys
        entries.zip(labels).flat_map { |entry, label| key_errors(entry, checks, label) } + repeated.map { "#{it} is defined twice" }
      end

      # Predicates that name an entity type the profile does not define
      #
      # @param predicates [Array<Hash>]
      # @param types [Array<String>]
      # @return [Array<String>]
      def reference_errors(predicates, types)
        predicates.flat_map do |predicate|
          named = predicate.values_at('subject', 'object').flatten.compact.uniq
          (named - types).map { "predicate #{predicate['name'].inspect}: #{it.inspect} is not an entity type of this profile" }
        end
      end
    end
  end
end
