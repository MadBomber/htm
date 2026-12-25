# frozen_string_literal: true

require_relative 'bulk_upsert'

class HTM
  # Controlled tag vocabularies: the terms of published taxonomies, kept in
  # vocabulary_terms
  #
  # A term has one tag name, its path. A taxonomy such as MeSH places a term
  # in several branches; the shortest position gives the path and the others
  # are kept as extra paths it can be found under, so one concept is one tag.
  module Vocabulary
    # What storing a vocabulary did. absent counts the stored terms that the
    # new file does not have; they are kept, because tags may stand for them.
    # renamed counts the tags that follow a term to its new place.
    Result = Data.define(:vocabulary, :counts, :absent, :renamed) do
      # @return [Hash] vocabulary:, read:, inserted:, updated:, unchanged:, absent:, renamed:
      def to_h = { vocabulary:, **counts.to_h, unchanged: counts.unchanged, absent:, renamed: }
    end

    COLUMNS = %i[label path extra_paths synonyms names].freeze

    class << self
      # Store the terms of a vocabulary, or bring the stored ones up to date.
      # Storing the same terms again changes nothing. All or nothing is stored.
      #
      # @param name [String, Symbol] what the vocabulary is called ("mesh")
      # @param terms [Enumerable<HTM::Domain::Term>]
      # @return [Result]
      # @raise [HTM::DomainError] for a name that is not letters, digits, "-" and "_"
      def store(name, terms)
        name = name.to_s
        raise HTM::DomainError, "Unusable vocabulary name #{name.inspect}" unless Domain::Values.name?(name)

        rows   = rows(name, terms)
        result = HTM.db.transaction { write(name, rows) }
        Models::VocabularyTerm.db.run('ANALYZE vocabulary_terms')
        result
      end

      # @return [Hash{String => Integer}] the stored vocabularies and their number of terms
      def stored = Models::VocabularyTerm.group_and_count(:vocabulary).order(:vocabulary).to_hash(:vocabulary, :count)

      # Delete a vocabulary's terms. Tags made from them stay, as free tags.
      #
      # @param name [String, Symbol]
      # @return [Integer] terms deleted
      def remove(name) = Models::VocabularyTerm.of(name).delete

      # The rows of a vocabulary's terms, a repeated identifier taken once
      #
      # @param name [String]
      # @param terms [Enumerable<HTM::Domain::Term>]
      # @return [Hash{String => Hash}] external id => column values
      def rows(name, terms)
        taken = Set.new
        terms.each_with_object({}) do |term, rows|
          id = term.external_id
          next if rows.key?(id)

          path = distinct_path(term, taken)
          taken << path
          rows[id] = { vocabulary: name, external_id: id, label: term.label, path:, extra_paths: array(term.extra_paths - [path]),
                       synonyms: array(term.synonyms), names: array(term.folded_names) }
        end
      end

      private

      # @return [Result]
      def write(name, rows)
        counts = BulkUpsert.new(:vocabulary_terms, key: %i[vocabulary external_id], columns: COLUMNS).write(rows.each_value)
        absent = Models::VocabularyTerm.of(name).select_map(:external_id).count { !rows.key?(it) }
        Result.new(vocabulary: name, counts:, absent:, renamed: rename_tags(name))
      end

      # Give the tags made from a term its present path, so that a term a new
      # edition moved is still one tag. A name already in use is left alone.
      #
      # @return [Integer] tags renamed
      def rename_tags(name)
        HTM.db[<<~SQL, name].update
          UPDATE tags SET name = moved.path
          FROM (SELECT DISTINCT ON (terms.id) tags.id, terms.path
                FROM tags JOIN vocabulary_terms terms ON terms.id = tags.vocabulary_term_id
                WHERE terms.vocabulary = ? AND NOT EXISTS (SELECT 1 FROM tags same WHERE same.name = terms.path)
                ORDER BY terms.id, tags.id) moved
          WHERE tags.id = moved.id
        SQL
      end

      # Two terms may differ only in punctuation ("Cytochromes c" and
      # "Cytochromes c'"). The later one gets its identifier added, since a
      # tag stands for one term.
      def distinct_path(term, taken)
        path = term.path
        taken.include?(path) ? "#{path}-#{Domain::Slug.level(term.external_id)}" : path
      end

      def array(texts) = Sequel.pg_array(texts, :text)
    end
  end
end
