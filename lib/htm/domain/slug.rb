# frozen_string_literal: true

class HTM
  module Domain
    # Turns the names published standards use into the ones HTM uses
    module Slug
      # What unicode_normalize(:nfkd) splits off a letter with a diacritic
      COMBINING_MARKS = /\p{Mn}/
      # Dropped without leaving a gap, so "Alzheimer's" does not become "alzheimer-s"
      APOSTROPHES = /['’ʼ]/

      module_function

      # One level of a tag name: "Heart Defects, Congenital" => "heart-defects-congenital"
      #
      # @param text [String]
      # @return [String] "" for a text with no Latin letter or digit
      def level(text)
        plain(text).gsub(/[^a-z0-9]+/, '-').gsub(/\A-|-\z/, '')
      end

      # An entity type or predicate name: "worksFor", "gene associated with
      # condition" => "works_for", "gene_associated_with_condition"
      #
      # @param text [String]
      # @return [String] matches Values::TERM, or is "" for a text with no Latin letter or digit
      def term(text)
        words = text.gsub(/([a-z\d])([A-Z])/, '\1 \2').gsub(/([A-Z]+)([A-Z][a-z])/, '\1 \2')
        name  = plain(words).gsub(/[^a-z0-9]+/, '_').gsub(/\A_|_\z/, '')
        name.match?(/\A\d/) ? "type_#{name}" : name
      end

      # A text as names are compared: case, punctuation, spacing and the
      # width of characters ignored; letters of every script kept
      #
      # @param text [String]
      # @return [String] "Heart Defects, Congenital" => "heart defects congenital"
      def fold(text) = text.unicode_normalize(:nfkc).downcase.gsub(/[^\p{L}\p{M}\p{N}]+/, ' ').strip

      # @param text [String]
      # @return [String] lowercase, without diacritics and apostrophes
      def plain(text) = text.gsub(APOSTROPHES, '').unicode_normalize(:nfkd).gsub(COMBINING_MARKS, '').downcase
    end
  end
end
