# frozen_string_literal: true

require_relative '../hierarchy'
require_relative '../n_triples'

class HTM
  module Domain
    module Importers
      # SKOS thesauri: UNESCO, AGROVOC, Library of Congress Subject Headings,
      # Getty AAT, ESCO and most other subject vocabularies
      #
      # Read as N-Triples only, one statement per line, which needs no RDF
      # library. Most publishers offer it; `riot --output=ntriples` or
      # `rapper -o ntriples` converts Turtle and RDF/XML.
      module Skos
        extend Importer

        SKOS = 'http://www.w3.org/2004/02/skos/core#'
        TYPE = 'http://www.w3.org/1999/02/22-rdf-syntax-ns#type'
        # The predicates that are read => what they say about their subject
        READ = {
          "#{SKOS}prefLabel" => :labels, "#{SKOS}altLabel" => :synonyms, "#{SKOS}hiddenLabel" => :synonyms,
          "#{SKOS}broader" => :broader, "#{SKOS}narrower" => :narrower, TYPE => :types,
          'http://www.w3.org/2002/07/owl#deprecated' => :deprecated
        }.freeze

        # What the file says about one concept; labels and synonyms are [text, language] pairs
        Concept = Data.define(:labels, :synonyms, :broader, :narrower, :types, :deprecated) do
          def initialize(**) = super(labels: [], synonyms: [], broader: [], narrower: [], types: [], deprecated: [], **)

          # @return [Boolean] whether it is a concept in use (a scheme or a collection also has a label)
          def usable? = types.include?("#{SKOS}Concept") && labels.any? && deprecated.none? { |text, _| %w[true 1].include?(text) }

          # @param language [String]
          # @return [String] the label in the language, else one without a language, else any
          def label(language) = (in_language(labels, language) + labels.reject(&:last).map(&:first) + labels.map(&:first)).first

          # @param language [String]
          # @return [Array<String>] the other names in the language or without one
          def names(language)
            (in_language(labels + synonyms, language) + synonyms.reject(&:last).map(&:first)).uniq - [label(language)]
          end

          private

          # "en" also takes "en-GB"
          def in_language(texts, language)
            texts.select { |_, tag| tag && tag.downcase.split('-').first == language.downcase }.map(&:first)
          end
        end

        module_function

        # @param file [String, Pathname] an N-Triples file
        # @param language [String] the language of the labels to use
        # @return [Enumerator::Lazy<Term>] the concepts, placed by skos:broader and skos:narrower
        # @raise [HTM::DomainError] when a line is not N-Triples, or there are no concepts
        def vocabulary(file, language: 'en')
          concepts = concepts(file)
          raise HTM::DomainError, "#{file} has no skos:Concept" if concepts.empty?

          hierarchy = Hierarchy.new(concepts.transform_values { it.label(language) }, broader(concepts))
          concepts.lazy.map do |id, concept|
            Term.new(external_id: id, label: concept.label(language), synonyms: concept.names(language), positions: hierarchy.positions(id))
          end
        end

        # @param file [String, Pathname]
        # @param type [String] the entity type of its records
        # @param language [String]
        # @return [Enumerator::Lazy<AuthorityRecord>]
        def authority(file, type:, language: 'en')
          concepts(file).lazy.map do |id, concept|
            AuthorityRecord.new(external_id: id, name: concept.label(language), synonyms: concept.names(language), entity_type: type)
          end
        end

        # @param concepts [Hash{String => Concept}]
        # @return [Hash{String => Array<String>}] concept => broader concepts, from both directions
        def broader(concepts)
          above = concepts.transform_values { it.broader.dup }
          concepts.each { |id, concept| concept.narrower.each { above[it]&.push(id) } }
          above
        end

        # @param file [String, Pathname]
        # @return [Hash{String => Concept}] the usable concepts by IRI
        def concepts(file)
          found = Hash.new { |all, id| all[id] = Concept.new }
          NTriples.each(file) do |subject, predicate, object|
            field = READ[predicate]
            found[subject].public_send(field) << object if [subject, field, object].all?
          end
          found.select { |_, concept| concept.usable? }
        end
      end
    end
  end
end
