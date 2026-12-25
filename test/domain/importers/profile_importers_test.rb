# frozen_string_literal: true

require_relative '../../test_helper'

# The importers of schemas: LinkML (Biolink), JSON-LD (schema.org) and the UMLS Semantic Network
class ProfileImportersTest < Minitest::Test
  Importers = HTM::Domain::Importers
  STANDARDS = File.expand_path('../../fixtures/standards', __dir__)

  # LinkML

  def test_biolink_classes_and_slots
    types, predicates = read(Importers::Linkml, 'biolink_cut.yaml')

    assert_equal %w[biological_entity chemical_entity chemical_mixture disease disease_or_phenotypic_feature drug exposure_event gene
                    molecular_entity molecular_mixture phenotypic_feature treatment], types.keys.sort
    assert_equal ['biolink:Gene'], types['gene'].same_as
    refute_includes predicates, 'name', 'a slot that is not a relation'
  end

  def test_a_mixin_stands_for_the_topmost_classes_that_carry_it
    treats = read(Importers::Linkml, 'biolink_cut.yaml').last['treats']

    assert treats.allows?('chemical_entity', 'disease_or_phenotypic_feature')
    refute_includes treats.signatures.first.subject, 'drug', 'a drug is a chemical entity'
  end

  def test_a_slot_that_declares_neither_end_is_left_to_be_filled_in
    causes = read(Importers::Linkml, 'biolink_cut.yaml').last['causes']

    assert_equal [HTM::Domain::Signature.new(subject: [], object: [])], causes.signatures
  end

  def test_a_schema_without_biolinks_roots
    schema = Importers::Linkml::Schema.new({ 'classes' => { 'Person' => nil, 'Named' => { 'mixin' => true } },
                                             'slots' => { 'knows' => { 'domain' => 'Person', 'range' => 'Person' }, 'age' => { 'range' => 'integer' } } },
                                           type_root: 'named thing', predicate_root: 'related to')

    assert_equal [['Person'], ['knows'], ['Person']], [schema.types.keys, schema.predicates.keys, schema.accepted('knows', 'range')]
  end

  # schema.org

  def test_schema_org_classes_and_properties
    types, predicates = read(Importers::SchemaOrg, 'schemaorg_cut.jsonld')

    assert_equal %w[event organization person place postal_address thing], types.keys.sort
    assert predicates['works_for'].allows?('person', 'organization')
    assert_equal([['person'], []], predicates['birth_date'].signatures.first.then { [it.subject, it.object] })
  end

  # UMLS Semantic Network

  def test_semantic_network_triples_are_never_widened
    types, predicates = read(Importers::SemanticNetwork, 'semantic_network_handmade.txt')

    assert_equal %w[clinical_drug disease_or_syndrome medical_device organism physical_object sign_or_symptom virus], types.keys.sort
    assert_equal %w[causes treats], predicates.keys.sort
    assert predicates['treats'].allows?('clinical_drug', 'sign_or_symptom')
    refute predicates['treats'].allows?('medical_device', 'sign_or_symptom'), 'no line states it'
  end

  # files of another kind

  def test_files_of_another_kind_are_refused
    [Importers::Linkml, Importers::SchemaOrg, Importers::SemanticNetwork].each do |importer|
      assert_raises(HTM::DomainError, importer.name) { importer.profile("#{STANDARDS}/hgnc_cut.txt") }
    end
  end

  private

  # @return [Array(Hash, Hash)] the types and the predicates by name
  def read(importer, file)
    importer.profile("#{STANDARDS}/#{file}").partition { it.is_a?(HTM::Domain::TypeDef) }.map { |defs| defs.to_h { [it.name, it] } }
  end
end
