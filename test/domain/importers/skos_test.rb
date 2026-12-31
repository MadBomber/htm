# frozen_string_literal: true

require_relative '../../test_helper'
require 'tempfile'

# The SKOS importer, against concepts cut from the UNESCO Thesaurus
class SkosImporterTest < Minitest::Test
  Skos = HTM::Domain::Importers::Skos
  FILE = File.expand_path('../../fixtures/standards/unesco_cut.nt', __dir__)
  BASE = 'http://vocabularies.unesco.org/thesaurus/'

  def test_concepts_are_placed_under_their_broader_concepts
    terms = Skos.vocabulary(FILE).to_h { [it.label, it] }

    assert_equal 'research-work:field-work:interviews', terms['Interviews'].path
    assert_equal "#{BASE}concept10003", terms['Interviews'].external_id
    assert_equal 2, terms['USSR'].paths.size
    assert_equal ['Soviet Union'], terms['USSR'].synonyms
  end

  def test_collections_and_the_scheme_are_not_terms
    assert_equal 7, Skos.vocabulary(FILE).to_a.size
  end

  def test_the_labels_of_another_language
    terms = Skos.vocabulary(FILE, language: 'fr').to_h { [it.external_id, it] }

    assert_equal(['Entretien', ['Entrevue']], terms["#{BASE}concept10003"].then { [it.label, it.synonyms] })
  end

  def test_a_label_without_latin_letters_gets_a_level_from_its_identifier
    term = Skos.vocabulary(FILE, language: 'ru').find { it.external_id == "#{BASE}concept813" }

    assert_equal 'http-vocabularies-unesco-org-thesaurus-concept813', term.path
    assert_includes term.folded_names, 'азия и регион тихого океана'
  end

  def test_as_an_authority
    record = Skos.authority(FILE, type: 'location').find { it.name == 'USSR' }

    assert_equal [["Soviet Union"], 'location'], [record.synonyms, record.entity_type]
  end

  def test_narrower_places_a_concept_too_and_deprecated_ones_are_left_out
    triples = concept('a', 'Top') + concept('b', 'Below') + concept('c', 'Old') +
              "<b> <#{Skos::SKOS}prefLabel> \"Inferior\" .\n" \
              "<a> <#{Skos::SKOS}narrower> <b> . # a comment\n\n" \
              "<c> <http://www.w3.org/2002/07/owl#deprecated> \"true\"^^<http://www.w3.org/2001/XMLSchema#boolean> .\n"

    assert_equal %w[top top:below], paths(triples)
  end

  def test_concepts_in_a_circle_are_still_placed
    circle = concept('a', 'One') + concept('b', 'Two') + "<a> <#{Skos::SKOS}broader> <b> .\n<b> <#{Skos::SKOS}broader> <a> .\n"

    assert_equal %w[one one:two], paths(circle)
  end

  def test_escapes_in_a_literal
    assert_equal "é \"x\"\n\u{1F600}\\", HTM::Domain::NTriples.unescape('\u00E9 \"x\"\n\U0001F600\\\\')
  end

  def test_turtle_is_refused_with_the_line
    error = assert_raises(HTM::DomainError) { paths("@prefix skos: <#{Skos::SKOS}> .\n") }

    assert_match(/line 1 is not N-Triples \(Turtle and RDF.XML must be converted first\)/, error.message)
  end

  def test_a_file_without_concepts_is_refused
    assert_raises(HTM::DomainError) { paths("<a> <b> <c> .\n") }
  end

  private

  def concept(id, label) = "<#{id}> <#{Skos::TYPE}> <#{Skos::SKOS}Concept> .\n<#{id}> <#{Skos::SKOS}prefLabel> \"#{label}\"@en .\n"

  def paths(triples)
    Tempfile.create('skos') do |file|
      file.write(triples)
      file.flush
      Skos.vocabulary(file.path).map(&:path).to_a
    end
  end
end
