# frozen_string_literal: true

require_relative 'slug'

class HTM
  module Domain
    # One term of a published taxonomy, whatever format it came in
    #
    # external_id - the standard's identifier ("D004314")
    # label       - the name as published ("Heart Defects, Congenital")
    # synonyms    - other names for it
    # positions   - where it is in the taxonomy, each a list of labels from
    #               the root down to the term. The first gives the term's one
    #               tag; it can also be found under the others.
    Term = Data.define(:external_id, :label, :synonyms, :positions) do
      def initialize(external_id:, label:, synonyms: [], positions: [[label]]) = super

      # @return [String] the tag name: the first position, a level per label
      def path = paths.first

      # @return [Array<String>] the tag names of the other positions
      def extra_paths = paths.drop(1)

      # @return [Array<String>] every position as a tag name, each once
      def paths = positions.map { |labels| labels.map { level(it) }.join(':') }.uniq

      # @return [Array<String>] the label and the synonyms as they are compared with a text
      def folded_names = [label, *synonyms].map { Slug.fold(it) }.reject(&:empty?).uniq

      private

      # A level for a label; the identifier stands in for a label with no Latin letter
      def level(text) = [Slug.level(text), Slug.level(external_id)].find { !it.empty? } || 'term'
    end

    # One record of a published authority file: one real thing
    #
    # external_id - its identifier, with the prefix the authority uses ("HGNC:4984")
    # name        - its approved name ("HMGN1")
    # synonyms    - other names for the same thing
    # entity_type - the HTM entity type it is a record of ("gene")
    AuthorityRecord = Data.define(:external_id, :name, :synonyms, :entity_type) do
      def initialize(external_id:, name:, entity_type:, synonyms: []) = super
    end
  end
end
