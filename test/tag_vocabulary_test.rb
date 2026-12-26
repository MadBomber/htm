# frozen_string_literal: true

require_relative 'test_helper'

# tag.mode controlled and mixed: the shortlist, what is accepted, and finding
# tags by a term's other positions. The vocabulary is cut from MeSH.
class TagVocabularyTest < Minitest::Test
  MESH    = File.expand_path('fixtures/standards/mesh_desc2026_cut.xml', __dir__)
  DOMAINS = File.expand_path('fixtures/tagging', __dir__)
  DISEASE = 'diseases:congenital-hereditary-and-neonatal-diseases-and-abnormalities'
  DOWN    = "#{DISEASE}:congenital-abnormalities:abnormalities-multiple:down-syndrome".freeze
  HEART   = 'diseases:cardiovascular-diseases:cardiovascular-abnormalities:heart-defects-congenital'
  TEXT    = 'Humans with trisomy 21 often have congenital heart defects.'

  def setup
    skip_without_database
    configure_htm_with_mocks
    HTM::DomainImport.run(:mesh, MESH, as: :vocabulary, name: 'mesh_test')
    HTM.config.domain.path     = DOMAINS
    HTM.config.domain.profiles = ['medicine']
    HTM.config.tag.mode        = :controlled
    @asked = []
  end

  def teardown
    HTM::Models::NodeTag.where(node_id: @node_id).delete if @node_id
    HTM::Models::Node.with_deleted.where(id: @node_id).delete if @node_id
    HTM::Models::Tag.with_deleted.where(Sequel.like(:name, 'diseases:%')).or(Sequel.like(:name, 'tvtest:%')).delete if database_available?
    HTM::Vocabulary.remove('mesh_test') if database_available?
    HTM::TagService.reset_circuit_breaker!
    reset_htm_configuration
  end

  # the shortlist

  def test_terms_are_found_by_a_synonym_and_by_the_words_of_their_label
    assert_equal ['Heart Defects, Congenital', 'Down Syndrome'], labels(TEXT).first(2)
  end

  def test_the_stop_list_and_the_depth_of_the_profile_are_kept
    refute_includes labels(TEXT), 'Humans'
    refute_includes labels('a female patient'), 'Female'
    assert_empty deeper_than(6)
  end

  def test_the_shortlist_has_a_limit
    assert_equal(['Heart Defects, Congenital'], HTM::TagVocabulary.candidates(TEXT, limit: 1).terms.map { it[:label] })
  end

  def test_a_text_without_words_has_no_candidates
    assert_empty HTM::TagVocabulary.candidates(' !? ')
  end

  def test_the_phrases_of_a_text
    assert_equal ['down', 'syndrome', 'down syndrome', 'in down', 'in down syndrome'].sort, HTM::TagVocabulary.phrases('In Down-Syndrome').sort
  end

  # controlled

  def test_controlled_mode_yields_no_tag_outside_the_vocabulary
    answer([DOWN, 'medicine:genetics', "#{DISEASE}:made-up", 'NONE'])

    assert_equal [DOWN], HTM::TagService.extract(TEXT, existing_ontology: ['database:postgresql'])
    assert_includes @asked.first, HEART
    refute_includes @asked.first, 'database:postgresql'
  end

  def test_texts_with_candidates_of_their_own_do_not_share_a_call
    batching = ->(_text, _names) { [DOWN] }
    batching.define_singleton_method(:batch) { |*| raise 'one call for several texts' }
    HTM.config.tag_extractor = batching

    refute_predicate HTM::TagService, :batches?
    assert_equal [[DOWN], []], HTM::TagService.extract_batch([TEXT, 'Zzyzx'])
    HTM.config.tag.mode = :free
    assert_predicate HTM::TagService, :batches?
  end

  def test_a_label_or_a_last_level_stands_for_its_term
    answer(['- Down Syndrome', 'heart-defects-congenital'])

    assert_equal [DOWN, HEART], HTM::TagService.extract(TEXT)
  end

  def test_no_model_is_asked_when_no_term_is_in_sight
    answer([DOWN])

    assert_empty HTM::TagService.extract('PostgreSQL has a GIN index.')
    assert_empty @asked
  end

  # mixed

  def test_mixed_mode_takes_terms_as_they_are_and_checks_the_rest
    HTM.config.tag.mode = :mixed
    answer([DOWN, 'tvtest:cardiologists', 'Not A Tag'])

    assert_equal [DOWN, 'tvtest:cardiologists'], HTM::TagService.extract(TEXT)
  end

  def test_mixed_mode_without_a_term_in_sight_is_free_mode
    HTM.config.tag.mode = :mixed
    answer(['database:postgresql'])

    assert_equal ['database:postgresql'], HTM::TagService.extract('PostgreSQL has a GIN index.', existing_ontology: ['database'])
    assert_equal [['database']], @asked
  end

  # prompts

  def test_the_controlled_prompt_lists_the_terms
    prompt = HTM.config.build_tag_extraction_prompt(TEXT, HTM::TagVocabulary.candidates(TEXT).names)

    assert_includes prompt, "#{HEART}\n#{DOWN}"
    assert_includes prompt, "TEXT: #{TEXT}"
    refute_includes prompt, 'Existing taxonomy paths'
  end

  def test_the_mixed_prompt_is_the_free_one_with_the_terms
    HTM.config.tag.mode = :mixed
    prompt = HTM.config.build_tag_extraction_prompt(TEXT, HTM::TagVocabulary.candidates(TEXT).names)

    assert_includes prompt, "may fit:\n#{HEART}"
    assert_includes prompt, 'TAG FORMAT: domain:category'
  end

  # tags in the database

  def test_a_tag_keeps_its_term_and_is_found_under_every_position
    tag_a_node([DOWN])
    memory = HTM::LongTermMemory.new(HTM.config)
    other  = "#{DISEASE}:congenital-abnormalities:chromosome-disorders"

    assert_equal 'D004314', HTM::Models::VocabularyTerm.first(id: HTM::Models::Tag.first(name: DOWN).vocabulary_term_id).external_id
    [DISEASE, other, 'diseases:nervous-system-diseases'].each do |topic|
      assert_includes memory.nodes_by_topic(topic).map { it['id'] }, @node_id, topic
      assert_includes HTM::LongTermMemory::RelevanceScorer::TagSearch.query([topic], :any, HTM::SearchFilters.none).select_map(Sequel[:nodes][:id]), @node_id
    end
    assert_equal [DOWN], HTM::TagVocabulary.tags_under([other], limit: 5)
  end

  def test_a_query_finds_the_tags_below_the_term_it_names
    tag_a_node([DOWN])
    answer(["#{DISEASE}:congenital-abnormalities:chromosome-disorders"])

    assert_equal [DOWN], HTM::LongTermMemory.new(HTM.config).find_query_matching_tags('chromosome disorders')
  end

  def test_a_term_that_moves_takes_its_tag_along
    tag_a_node([DOWN])
    moved  = HTM::Domain::Term.new(external_id: 'D004314', label: 'Down Syndrome', positions: [['Diseases', 'Trisomies', 'Down Syndrome']])
    result = HTM::Vocabulary.store('mesh_test', [moved])

    assert_equal 1, result.renamed
    assert_equal ['diseases:trisomies:down-syndrome'], HTM::Models::Node[@node_id].tags.map(&:name)
  end

  def test_a_vocabulary_tag_is_not_merged_away
    tag_a_node([DOWN])

    assert_raises(ArgumentError) { HTM::Robots::Actions.merge_tags(from: DOWN, into: 'tvtest:trisomy') }
  end

  def test_usage_counts_tags_on_one_memory
    before = HTM::Models::Tag.usage
    tag_a_node([DOWN])
    after = HTM::Models::Tag.usage

    assert_equal([1, 1, 1], %i[tags used_once from_vocabulary].map { after[it] - before[it] })
    assert_in_delta after[:used_once].fdiv(after[:tags]), after[:used_once_share], 0.001
  end

  # nothing configured

  def test_free_mode_reads_no_vocabulary
    HTM.config.tag.mode = :free
    tag_a_node(['tvtest:free'])
    answer(['tvtest:free'])
    queries = capture_queries do
      HTM::TagService.extract(TEXT)
      HTM::LongTermMemory.new(HTM.config).nodes_by_topic('tvtest')
      HTM::TagVocabulary.link(['tvtest:free'])
      HTM::Models::Tag.with_prefix('tvtest').all
    end

    refute(queries.any? { it.include?('vocabulary_terms') }, queries.join("\n"))
    assert_equal HTM::Models::Tag.under_sql('t.name', 'w.name'), HTM::TagVocabulary.under_sql('t', 'w.name')
  end

  # settings

  def test_a_mode_that_needs_a_vocabulary_is_checked
    config = HTM::Config.new
    config.tag.mode = :controlled

    assert_match(/needs an active domain profile/, assert_raises(StandardError) { config.validate_tag_mode }.message)
    config.tag.mode = :strict
    assert_match(/tag.mode must be one of: free, controlled, mixed/, assert_raises(StandardError) { config.validate_tag_mode }.message)
  end

  def test_the_limits_of_a_vocabulary_are_checked
    values = HTM::Domain::Values

    [nil, 'mesh', { 'name' => 'mesh' }, { 'name' => 'mesh', 'max_depth' => 3, 'stop' => ['Humans'] }].each { assert values.tag_source?(it), it.inspect }
    ['My Mesh', {}, { 'name' => 'mesh', 'depth' => 3 }, { 'name' => 'mesh', 'max_depth' => 0 }, { 'name' => 'mesh', 'stop' => 'Humans' }]
      .each { refute values.tag_source?(it), it.inspect }
  end

  private

  def labels(text) = HTM::TagVocabulary.candidates(text).terms.map { it[:label] }

  def deeper_than(depth) = HTM::Models::VocabularyTerm.offered(**HTM.config.active_domain.tag_sources.first.to_h).select_map(:path).select { it.count(':') >= depth }

  # An extractor that notes what it is given and answers with +tags+
  def answer(tags)
    HTM.config.tag_extractor = lambda do |_text, names|
      @asked << names
      tags
    end
  end

  def tag_a_node(names)
    @node_id = HTM::Models::Node.create(content: "tag vocabulary test #{SecureRandom.hex(4)}", token_count: 5).id
    HTM::Models::NodeTag.link_names(node_id: @node_id, names:)
    HTM::TagVocabulary.link(names)
  end

  def capture_queries
    log = StringIO.new
    logger = Logger.new(log)
    HTM.db.loggers << logger
    yield
    log.string.lines
  ensure
    HTM.db.loggers.delete(logger)
  end
end
