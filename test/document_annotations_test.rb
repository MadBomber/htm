# frozen_string_literal: true

require_relative 'test_helper'
require 'tmpdir'

# Files that arrive with subject headings or annotations: tags from the
# frontmatter, entities from PubTator (a handmade reply) and the fallbacks.
class DocumentAnnotationsTest < Minitest::Test
  PROFILES  = File.expand_path('fixtures/annotations', __dir__)
  REPLY     = File.read("#{PROFILES}/pubtator_handmade.json").freeze
  MESH      = File.expand_path('fixtures/standards/mesh_desc2026_cut.xml', __dir__)
  PUB_TATOR = HTM::Annotators::PubTator

  def setup
    skip_without_database
    configure_htm_with_mocks
    PUB_TATOR.reset_circuit_breaker!
    HTM::DomainImport.run(:mesh, MESH, as: :vocabulary, name: 'mesh_test')
    @asked = []
    HTM.configure do |config|
      config.domain.path = PROFILES
      config.domain.profiles = %w[papers]
      config.entity.enabled = true
      config.tag_extractor = ->(text, _) { ask(:tags, text, ['llm:tag']) }
      config.entity_extractor = ->(text, _) { ask(:entities, text, []) }
    end
    @dir = Dir.mktmpdir
    @htm = HTM.new(robot_name: 'Annotations Test')
  end

  def teardown
    return unless database_available? && @dir

    @htm.unload_file("#{@dir}/paper.md")
    HTM::Models::Node.dataset.unfiltered.where(Sequel.like(:content, '%invented%')).delete
    HTM::Models::Entity.with_deleted.where(entity_type: %w[gene disease]).delete
    HTM::Models::Tag.where(vocabulary_term_id: HTM::Models::VocabularyTerm.of('mesh_test').select(:id)).delete
    HTM::Models::Tag.where(name: 'llm:tag').delete
    HTM::Vocabulary.remove('mesh_test')
    FileUtils.rm_rf(@dir)
    reset_htm_configuration
  end

  # headings

  def test_headings_tag_the_chunks_without_a_tag_call
    chunks = load("mesh_major: [Down Syndrome/genetics*]\nmesh: [\"Heart Defects, Congenital\", Humans, Nonesuch]")

    assert_equal([%w[down-syndrome heart-defects-congenital], %w[down-syndrome]], chunks.map { last_levels(it) })
    refute_includes @asked.map(&:first), :tags
    assert(chunks.all? { HTM::EnrichmentStamp.on?(it.refresh, :tags) })
    assert_empty HTM::Models::Tag.where(name: tag_names(chunks.first), vocabulary_term_id: nil).select_map(:name)
  end

  def test_a_chunk_no_heading_applies_to_is_tagged_by_the_extractor
    chunks = load('mesh: ["Heart Defects, Congenital"]')

    assert_equal([%w[heart-defects-congenital], %w[tag]], chunks.map { last_levels(it) })
    assert_equal(1, @asked.count { it.first == :tags })
  end

  def test_headings_added_later_tag_chunks_that_did_not_change
    load('title: A study')
    chunks = load('mesh_major: Down Syndrome')

    assert(chunks.all? { last_levels(it).include?('down-syndrome') })
  end

  def test_a_heading_is_found_by_identifier_label_or_synonym
    found = ['D004314', 'down syndrome', 'Trisomy 21'].map { HTM::TagVocabulary.heading(it, 'mesh_test')&.label }

    assert_equal ['Down Syndrome'] * 3, found
    assert_nil HTM::TagVocabulary.heading('Humans', 'mesh_test'), 'the profile stops it'
  end

  # entities named in the frontmatter

  def test_frontmatter_entities_go_to_the_chunks_that_name_them_else_to_the_first
    chunks = load('genes: [HMGN1, GATA1]')

    assert_equal([%w[GATA1 HMGN1], []], chunks.map { entities(it).map(&:name) })
    HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: chunks.first.id)
    assert_equal %w[GATA1 HMGN1], entities(chunks.first).map(&:name)
  end

  # the annotator

  def test_an_annotated_paper_needs_no_entity_call_and_is_asked_about_once
    first, second = with_replies(REPLY) { load('pmid: 12345') }

    assert_equal([['HMGN1', { 'ncbi_gene' => ['NCBIGene:3150'] }], ['Heart Defects Congenital', { 'mesh' => ['MESH:D006330'] }]],
                 entities(first).sort_by(&:entity_type).reverse.map { [it.name, identifiers(it)] })
    assert_equal([['Down Syndrome', { 'mesh' => ['MESH:D004314'] }]], entities(second).map { [it.name, identifiers(it)] })
    refute_includes @asked.map(&:first), :entities
    assert_equal ['12345'], @requested
  end

  def test_only_the_paper_id_is_in_the_request
    assert_equal(['/research/pubtator3-api/publications/export/biocjson?pmids=12345',
                  '/research/pubtator3-api/publications/pmc_export/biocjson?pmcids=PMC77'],
                 [{ 'pmid' => 12_345 }, { 'pmcid' => 'pmc77' }].map { PUB_TATOR.url(PUB_TATOR.document_id(it)).request_uri })
    assert_nil PUB_TATOR.document_id('pmid' => '1&x=secret')
  end

  def test_an_unknown_paper_falls_back_to_the_extractor_and_is_not_asked_about_again
    with_replies('{}') { load('pmid: 12345') }

    assert_equal(2, @asked.count { it.first == :entities })
    assert_equal ['12345'], @requested
  end

  def test_a_failing_service_falls_back_to_the_extractor_until_its_circuit_opens
    PUB_TATOR.stub(:get, ->(_) { raise Net::ReadTimeout }) { load('pmid: 12345') }

    assert_equal(2, @asked.count { it.first == :entities })
    assert_nil source.annotations
    HTM.config.circuit_breaker.failure_threshold.times do
      PUB_TATOR.stub(:get, ->(_) { raise Net::ReadTimeout }) { HTM::DocumentAnnotations.for_source(source) }
    end
    assert_predicate PUB_TATOR.circuit_breaker, :open?
    assert_empty HTM::DocumentAnnotations.for_source(source)
  end

  def test_a_file_without_a_paper_id_asks_nobody
    with_replies(REPLY) { load('title: A study') }

    assert_empty @requested
    assert_equal(2, @asked.count { it.first == :entities })
  end

  def test_an_annotator_is_not_asked_while_entities_are_off_or_no_profile_names_it
    HTM.config.entity.enabled = false
    with_replies(REPLY) { load('pmid: 12345') }
    HTM.config.entity.enabled = true
    HTM.config.domain.profiles = %w[general]

    assert_empty @requested
    refute_predicate HTM::DocumentAnnotations, :enabled?
    assert_nil HTM::DocumentAnnotations.mentions(source.chunks.first)
    assert_empty HTM::HeadingTags.apply(source.chunks.first)
  end

  def test_an_identifier_decides_before_the_name
    HTM.config.domain.profiles = %w[papers]
    syndrome = resolve('Down Syndrome', 'MESH:D004314')

    assert_equal syndrome.id, resolve('Mongolism', 'MESH:D004314').id
    syndrome.add_alias('DS')
    refute_equal syndrome.id, resolve('DS', 'MESH:D000001').id, 'an alias does not override another identifier'
  end

  def test_pub_tator_annotations_are_read_without_uncertain_identifiers
    found = PUB_TATOR.annotations(JSON.parse(REPLY)).to_h { [it['text'], it.values_at('name', 'identifiers')] }

    assert_equal ['people', { 'ncbi_taxonomy' => 'NCBITaxon:9606' }], found['people']
    assert_equal ['necroptosis', {}], found['necroptosis']
    assert_equal({}, found['HMGN1/GATA1'].last)
  end

  def test_profile_entries_are_checked
    values = HTM::Domain::Values

    assert values.frontmatter?('mesh' => { 'tags' => 'mesh', 'every_chunk' => true }, 'genes' => { 'entities' => 'gene' })
    [{ 'mesh' => {} }, { 'mesh' => 'mesh' }, { 'mesh' => { 'tags' => 'mesh', 'entities' => 'gene' } },
     { 'genes' => { 'entities' => 'gene', 'every_chunk' => true } }].each { refute values.frontmatter?(it), it.inspect }
    assert values.annotator?('name' => 'pubtator', 'types' => { 'Gene' => 'gene' })
    refute values.annotator?('name' => 'pubtator', 'url' => 'https://example.com')
    assert_raises(HTM::DomainError) { HTM::Annotators.fetch('nobody') }
  end

  private

  def ask(kind, text, answer) = answer.tap { @asked << [kind, text] }

  # Load a paper of two chunks and return them
  def load(frontmatter)
    HTM.config.chunking.chunk_size = 160
    HTM.config.chunking.chunk_overlap = 0
    path = "#{@dir}/paper.md"
    File.write(path, <<~TEXT)
      ---
      #{frontmatter}
      ---
      # HMGN1

      HMGN1 and heart defects (congenital heart defects) in an invented study, written for this test and for nothing else at all.

      # Trisomy

      Trisomy 21, or Down syndrome, was invented for twelve people in this test, who do not exist anywhere else.
    TEXT
    @htm.load_file(path, force: true)
    source.chunks.tap { assert_equal 2, it.size }
  end

  def source = HTM::Models::FileSource.by_path("#{@dir}/paper.md").first

  # PubTator answers with +body+; @requested keeps the ids it was asked about
  def with_replies(body, &)
    @requested = []
    PUB_TATOR.stub(:get, ->(uri) { body.tap { @requested << uri.query[/\d+/] } }, &)
  end

  def tag_names(node) = node.tags_dataset.select_order_map(:name)
  def last_levels(node) = tag_names(node).map { it.split(':').last }.sort

  def entities(node)
    ids = HTM::Models::NodeEntity.for_node(node.id).select_map(:entity_id)
    HTM::Models::Entity.where(id: ids).order(:name).all
  end

  def identifiers(entity) = HTM::Models::EntityIdentifier.by_entity([entity.id]).fetch(entity.id, {})

  def resolve(name, external_id) = HTM::EntityResolver.resolve(name:, type: 'disease', identifiers: { 'mesh' => external_id })
end
