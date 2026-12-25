# frozen_string_literal: true

require_relative 'test_helper'

# Entity authorities: storing them, resolving names with them, looking up by
# identifier and what the curator makes of identifiers. The authorities are
# cut from HGNC and MeSH.
class EntityAuthorityTest < Minitest::Test
  STANDARDS = File.expand_path('fixtures/standards', __dir__)
  PROFILES  = File.expand_path('fixtures/authorities', __dir__)
  HGNC      = { id: 'hgnc_id', label: 'symbol', synonyms: %w[alias_symbol prev_symbol], type: 'gene' }.freeze
  CURATOR   = HTM::Robots::Teams::EntityCurator

  def setup
    skip_without_database
    configure_htm_with_mocks
    HTM::DomainImport.run(:tsv, "#{STANDARDS}/hgnc_cut.txt", as: :authority, name: 'hgnc_test', **HGNC)
    HTM::DomainImport.run(:mesh, "#{STANDARDS}/mesh_desc2026_cut.xml", as: :authority, name: 'mesh_test')
    HTM.config.domain.path     = PROFILES
    HTM.config.domain.profiles = %w[genes general]
  end

  def teardown
    return unless database_available?

    HTM::Models::Entity.with_deleted.where(entity_type: %w[gene disease]).delete
    HTM::Models::Entity.with_deleted.where(name: 'CAT', entity_type: 'product').delete
    %w[hgnc_test mesh_test].each { HTM::Authority.remove(it) }
    reset_htm_configuration
  end

  # storing

  def test_importing_an_authority_twice_changes_nothing
    again = HTM::DomainImport.run(:tsv, "#{STANDARDS}/hgnc_cut.txt", as: :authority, name: 'hgnc_test', **HGNC)

    assert_equal({ authority: 'hgnc_test', read: 7, inserted: 0, updated: 0, unchanged: 7, absent: 0 }, again.to_h)
    assert_equal 7, HTM::Authority.stored['hgnc_test']
  end

  def test_an_unusable_name_is_refused
    assert_raises(HTM::DomainError) { HTM::Authority.store('My Genes', []) }
  end

  # resolving

  def test_an_approved_symbol_and_a_previous_one_are_one_entity
    first  = resolve('HMG14')
    second = resolve('HMGN1')

    assert_equal first.id, second.id
    assert_equal ['HMGN1', { 'hgnc_test' => ['HGNC:4984'] }], [second.name, identifiers(second)]
    assert_includes second.aliases, 'HMG14'
    assert_includes second.aliases, 'MGC104230'
  end

  def test_similar_names_of_different_genes_stay_apart_even_with_fuzzy_resolution
    HTM.config.entity.resolution = :fuzzy
    HTM.config.entity.fuzzy_threshold = 0.4

    assert_equal([%w[GATA1 HGNC:4170], %w[GATA2 HGNC:4171]],
                 %w[GATA1 GATA2].map { resolve(it) }.map { [it.name, identifiers(it)['hgnc_test'].first] })
  end

  def test_case_counts_unless_the_profile_says_otherwise
    assert_empty identifiers(resolve('cat'))
    assert_equal 'Down Syndrome', resolve('trisomy 21', type: 'disease').name
  end

  def test_an_authority_is_not_asked_about_other_types
    HTM.config.entity.custom_types = 'product'

    assert_empty identifiers(resolve('CAT', type: 'product'))
  end

  def test_a_synonym_of_two_records_gives_a_new_entity
    store(record('T:1', 'ALPHA1', %w[SHARED OWN1]), record('T:2', 'BETA2', %w[SHARED]))
    alpha = resolve('ALPHA1')
    odd   = resolve('SHARED')

    refute_equal alpha.id, odd.id
    assert_empty identifiers(odd)
    assert_equal ['OWN1'], alpha.aliases, 'a shared synonym is not an alias'
  end

  def test_an_approved_name_comes_before_a_synonym
    store(record('T:1', 'ALPHA1'), record('T:2', 'BETA2', %w[ALPHA1]))

    assert_equal ['T:1'], identifiers(resolve('ALPHA1'))['hgnc_test']
  end

  def test_an_entity_known_before_the_authority_gets_its_identifier
    known = HTM::Models::Entity.create(name: 'HMGN1', entity_type: 'gene')

    assert_equal known.id, resolve('HMG14').id
    assert_equal ['HGNC:4984'], identifiers(known)['hgnc_test']
  end

  def test_finding_creates_and_teaches_nothing
    assert_nil HTM::EntityResolver.new(name: 'HMG14', type: 'gene').find
    assert_equal 0, HTM::Models::Entity.of_type('gene').count
  end

  # looking up

  def test_an_identifier_is_looked_up_like_a_name
    gene = resolve('HMG14')

    assert_equal gene.id, HTM::EntityLookup.find!('HGNC:4984').id
    assert_raises(HTM::NotFoundError) { HTM::EntityLookup.find!('HGNC:1') }
  end

  def test_the_identifier_of_a_merged_entity_leads_to_the_one_standing_for_it
    gene  = resolve('GATA1')
    other = HTM::Models::Entity.create(name: 'Erythroid factor', entity_type: 'gene')
    gene.merge_into!(other)

    assert_equal other.id, HTM::EntityLookup.find!('HGNC:4170').id
    assert_equal ['HGNC:4170'], identifiers(other)['hgnc_test']
  end

  # curating

  def test_entities_with_one_identifier_merge_without_a_robot
    old  = HTM::Models::Entity.create(name: 'HMG14', entity_type: 'gene')
    gene = HTM::Models::Entity.create(name: 'HMGN1', entity_type: 'gene')
    [old, gene].each { resolve(it.name) }
    pair = pending.first

    assert pair[:same_identifier]
    assert_equal :same_identifier, CURATOR.obvious_rule(pair)
    curator.work_once(limit: 5)
    assert_equal 1, HTM::Models::Entity.canonical.of_type('gene').count
  end

  def test_entities_with_different_identifiers_are_never_a_pair
    first, second = %w[GATA1 GATA2].map { resolve(it) }

    assert_empty pending(min_similarity: 0.1)
    assert_raises(ArgumentError) { curator.mergeable!(first.id, second.id) }
  end

  def test_similar_entities_without_identifiers_are_still_a_pair
    %w[ZETA10 ZETA11].each { HTM::Models::Entity.create(name: it, entity_type: 'gene') }

    assert_equal 1, pending(min_similarity: 0.3).size
  end

  # nothing configured

  def test_without_an_authority_in_a_profile_no_query_asks_for_one
    HTM.config.domain.profiles = %w[general]
    HTM.config.entity.custom_types = 'gene'
    queries = capture_queries do
      resolve('HMG14')
      HTM::EntityLookup.find('HMG14')
    end

    refute(queries.any? { it.match?(/authority_records|entity_identifiers/) }, queries.join)
  end

  def test_profile_entries_for_authorities_are_checked
    values = HTM::Domain::Values

    [nil, ['hgnc'], [{ 'name' => 'mesh', 'case_sensitive' => false }]].each { assert values.authorities?(it), it.inspect }
    ['hgnc', ['My Genes'], [{ 'case_sensitive' => false }], [{ 'name' => 'mesh', 'case' => true }]].each { refute values.authorities?(it), it.inspect }
  end

  private

  def resolve(name, type: 'gene') = HTM::EntityResolver.resolve(name:, type:)

  # @return [Hash{String => Array<String>}] authority => identifiers
  def identifiers(entity) = HTM::Models::EntityIdentifier.by_entity([entity.id]).fetch(entity.id, {})

  def record(external_id, name, synonyms = []) = HTM::Domain::AuthorityRecord.new(external_id:, name:, synonyms:, entity_type: 'gene')

  def store(*records) = HTM::Authority.store('hgnc_test', records)

  def curator(min_similarity: 0.7)
    settings = HTM::Robots.settings.merge(entity_curator: { min_similarity: })
    CURATOR.new(settings:, robot_factory: ->(_) { flunk 'no robot should be asked' })
  end

  def pending(min_similarity: 0.7) = curator(min_similarity:).pending(1000).select { it[:type] == 'gene' }

  def capture_queries
    log    = StringIO.new
    logger = Logger.new(log)
    HTM.db.loggers << logger
    yield
    log.string.lines
  ensure
    HTM.db.loggers.delete(logger)
  end
end
