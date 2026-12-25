# frozen_string_literal: true

require_relative '../../test_helper'

# The OBO importer, against terms cut from the Gene Ontology and the Relation Ontology
class OboImporterTest < Minitest::Test
  Obo       = HTM::Domain::Importers::Obo
  STANDARDS = File.expand_path('../../fixtures/standards', __dir__)
  GO        = "#{STANDARDS}/go_cut.obo".freeze
  RO        = "#{STANDARDS}/ro_cut.obo".freeze

  def test_a_term_is_placed_under_each_broader_term
    term = Obo.vocabulary(GO).find { it.external_id == 'GO:0000001' }

    assert_equal ['mitochondrion inheritance', ['mitochondrial inheritance']], [term.label, term.synonyms]
    assert_equal ['biological-process:localization:organelle-localization:mitochondrion-localization:' \
                  'mitochondrion-distribution:mitochondrion-inheritance',
                  'biological-process:cellular-process:cellular-component-organization-or-biogenesis:cellular-component-organization:' \
                  'organelle-organization:organelle-inheritance:mitochondrion-inheritance'], term.paths
  end

  def test_obsolete_terms_are_skipped
    ids = Obo.vocabulary(GO).map(&:external_id).to_a

    assert_equal 13, ids.size
    refute_includes ids, 'GO:0000002'
  end

  def test_as_an_authority_only_exact_synonyms_name_the_same_thing
    stanza = Obo::Stanza.new(kind: 'Term', tags: { 'name' => ['x'], 'synonym' => ['"same" EXACT []', '"wider" BROAD []', '"a \"q\"" RELATED [G:1]'] })

    assert_equal ['same'], stanza.synonyms(Obo::SAME_THING)
    assert_equal ['same', 'a "q"'], stanza.synonyms(Obo::RELATED)
  end

  def test_an_authority_can_be_limited_to_a_namespace
    names = Obo.authority(GO, type: 'biological_process', namespace: 'molecular_function').map(&:name).to_a

    assert_equal ['molecular_function', 'catalytic activity'], names
  end

  def test_relations_become_predicates_with_the_types_they_state
    records = Obo.profile(RO)
    types, predicates = records.partition { it.is_a?(HTM::Domain::TypeDef) }
    realized = predicates.find { it.name == 'realized_in' }

    assert_equal %w[realizable_entity process occurrent], types.map(&:name)
    assert realized.allows?('realizable_entity', 'process')
    assert_equal [HTM::Domain::Signature.new(subject: [], object: [])], predicates.find { it.name == 'part_of' }.signatures
    assert_equal(['BFO:0000050', 'a core relation that holds between a part and its whole'],
                 predicates.find { it.name == 'part_of' }.then { [it.same_as.first, it.description] })
  end

  def test_a_file_without_stanzas_is_refused
    assert_match(/not an OBO file/, assert_raises(HTM::DomainError) { Obo.vocabulary(__FILE__) }.message)
  end
end
