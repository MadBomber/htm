# frozen_string_literal: true

require_relative '../test_helper'

# Finding and registering importers, delimited text, names and draft profiles
class DomainImportersTest < Minitest::Test
  HGNC    = File.expand_path('../fixtures/standards/hgnc_cut.txt', __dir__)
  BIOLINK = File.expand_path('../fixtures/standards/biolink_cut.yaml', __dir__)
  COLUMNS = { id: 'hgnc_id', label: 'symbol', synonyms: %w[alias_symbol prev_symbol], type: 'gene' }.freeze
  Slug    = HTM::Domain::Slug

  def teardown = HTM::Domain::Importers.unregister(:custom)

  # delimited text

  def test_the_columns_named_give_the_records
    records = HTM::Domain.read_standard(:tsv, HGNC, as: :authority, **COLUMNS).to_a
    hmgn1   = records.find { it.external_id == 'HGNC:4984' }

    assert_equal 7, records.size
    assert_equal %w[HMGN1 gene], [hmgn1.name, hmgn1.entity_type]
    assert_includes hmgn1.synonyms, 'HMG14'
  end

  def test_synonym_columns_as_text
    given = HTM::Domain.read_standard(:tsv, HGNC, as: :authority, **COLUMNS, synonyms: 'alias_symbol, prev_symbol')

    assert_equal HTM::Domain.read_standard(:tsv, HGNC, as: :authority, **COLUMNS).to_a, given.to_a
  end

  def test_a_missing_column_is_named
    error = assert_raises(HTM::DomainError) { HTM::Domain.read_standard(:tsv, HGNC, as: :authority, **COLUMNS, label: 'sybmol'.reverse).to_a }

    assert_match(/has no column lombys \(its columns: hgnc_id, symbol,/, error.message)
  end

  # registry

  def test_a_custom_importer_is_used_like_a_bundled_one
    HTM::Domain.register_importer(:custom, ->(file, as:, **options) { [file, as, options] })

    assert_equal ['f', :vocabulary, { x: 1 }], HTM::Domain.read_standard('custom', 'f', as: :vocabulary, x: 1)
  end

  def test_what_cannot_be_called_is_not_an_importer
    assert_raises(HTM::DomainError) { HTM::Domain.register_importer(:custom, 'text') }
  end

  def test_unknown_formats_and_kinds_name_the_possible_ones
    assert_match(/Unknown import format "owl" \(known: linkml, mesh, obo, schema_org, skos, tsv, umls\)/,
                 assert_raises(HTM::DomainError) { HTM::Domain.read_standard(:owl, 'f', as: :vocabulary) }.message)
    assert_match(/The Obo importer supplies vocabulary and authority and profile, not tags/,
                 assert_raises(HTM::DomainError) { HTM::Domain.read_standard(:obo, 'f', as: :tags) }.message)
  end

  # names

  def test_names_in_htms_form
    { 'Heart Defects, Congenital' => 'heart-defects-congenital', "Alzheimer's Disease" => 'alzheimers-disease',
      'Café' => 'cafe', 'Ménière – Syndrome!' => 'meniere-syndrome', 'Азия' => '' }.each { |label, level| assert_equal level, Slug.level(label) }
    { 'worksFor' => 'works_for', 'gene associated with condition' => 'gene_associated_with_condition',
      '3DModel' => 'type_3_d_model', 'URL' => 'url', 'HTTPServer' => 'http_server' }.each { |label, name| assert_equal name, Slug.term(label) }
  end

  def test_folded_names_ignore_case_and_punctuation_and_keep_every_script
    assert_equal ['heart defects congenital', 'азия'], [Slug.fold('Heart Defects,  CONGENITAL.'), Slug.fold('«Азия»')]
  end

  # drafts

  def test_a_draft_profile_is_yaml_to_be_finished_by_hand
    draft  = HTM::Domain.draft_profile(:linkml, BIOLINK, name: 'biomedical')
    data   = YAML.safe_load(draft)
    report = HTM::Domain::Checks.report(data)

    assert_match(/\A# Draft domain profile: 12 entity types and 9 predicates from biolink_cut.yaml/, draft)
    assert_equal ['biomedical', 'biolink:Gene'], [data['name'], data['entity_types'].find { it['name'] == 'gene' }['same_as']]
    assert_includes report.errors, 'predicate "causes": unusable subject []'
    assert report.errors.all? { it.end_with?('unusable subject []', 'unusable object []') }, report.errors.inspect
  end

  def test_long_descriptions_are_cut
    shorten = HTM::Domain::Draft.method(:shorten)

    assert_equal 'A first sentence of some length.', shorten.call("A first sentence\n of some length. #{'More. ' * 60}")
    assert_operator shorten.call('word ' * 100).length, :<=, HTM::Domain::Draft::MAX_DESCRIPTION + 3
    assert_nil shorten.call(nil)
  end
end
