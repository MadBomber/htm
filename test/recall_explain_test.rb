# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'
require 'htm/node_view'

# HTM::LongTermMemory::SearchExplanation on rows built by hand: no database
class SearchExplanationTest < Minitest::Test
  Explanation = HTM::LongTermMemory::SearchExplanation
  RrfSql      = HTM::LongTermMemory::HybridSearch::RrfSql

  # A row as hybrid search returns it, found by full-text, tags and vector search but not by entities
  ROW = {
    'id' => 7, 'content' => 'kept as it is', 'rrf_score' => 0.0484,
    'fulltext_rank' => 3, 'text_rank' => 1.06, 'tag_rank' => 1, 'matched_tags' => %w[database database:postgresql],
    'vector_rank' => 2, 'similarity' => 0.83, 'entity_rank' => nil, 'entity_matches' => 0
  }.freeze

  def test_hybrid_explains_each_search_that_found_the_row
    explain = Explanation.hybrid([ROW]).first['explain']

    assert_equal %w[strategy searches rrf_score adjustments], explain.keys
    assert_equal ['hybrid', 0.0484, []], explain.values_at('strategy', 'rrf_score', 'adjustments')
    assert_equal %w[fulltext tags vector], explain['searches'].keys
    assert_equal({ 'rank' => 3, 'score' => 1.06, 'score_name' => 'text_rank', 'rrf_term' => 1.0 / 63 }, explain['searches']['fulltext'])
    assert_equal({ 'rank' => 2, 'score' => 0.83, 'score_name' => 'similarity', 'rrf_term' => 1.0 / 62 }, explain['searches']['vector'])
  end

  def test_a_score_that_is_a_list_counts_as_its_size_and_is_kept
    tags = Explanation.hybrid([ROW]).first['explain']['searches']['tags']

    assert_equal({ 'rank' => 1, 'score' => 2, 'score_name' => 'tag_match_count',
                   'matched_tags' => %w[database database:postgresql], 'rrf_term' => 1.0 / 61 }, tags)
  end

  def test_the_rrf_terms_of_a_row_add_up_to_its_rrf_score
    row = ROW.merge('rrf_score' => (1.0 / 63) + (1.0 / 61) + (1.0 / 62))
    explain = Explanation.hybrid([row]).first['explain']

    assert_in_delta explain['rrf_score'], explain['searches'].values.sum { it['rrf_term'] }, 1e-12
  end

  def test_a_row_found_by_one_search_has_one_entry
    row = { 'id' => 8, 'rrf_score' => 1.0 / 61, 'entity_rank' => 1, 'entity_matches' => 2, 'fulltext_rank' => nil,
            'text_rank' => 0.0, 'similarity' => 0.0 }

    assert_equal({ 'entities' => { 'rank' => 1, 'score' => 2, 'score_name' => 'entity_matches', 'rrf_term' => 1.0 / 61 } },
                 Explanation.hybrid([row]).first['explain']['searches'])
  end

  def test_a_new_source_is_explained_without_a_change_to_the_explain_code
    graph = RrfSql::Source.new(name: 'gr', table: 'graph_ranked', from: 'graph_candidates', ranked_column: 'graph_weight',
                               order: 'graph_weight', ranking: 'ROW_NUMBER()',
                               score_fields: ['gr.rank as graph_rank', 'gr.graph_weight'], select_fields: [])
    row = ROW.merge('graph_rank' => 4, 'graph_weight' => 0.5)

    searches = Explanation.hybrid([row], sources: RrfSql::SOURCES.merge(graph:)).first['explain']['searches']

    assert_equal %w[fulltext tags vector graph], searches.keys
    assert_equal({ 'rank' => 4, 'score' => 0.5, 'score_name' => 'graph_weight', 'rrf_term' => 1.0 / 64 }, searches['graph'])
  end

  def test_every_source_names_the_rank_column_hybrid_rows_carry
    assert_equal(HTM::LongTermMemory::HybridSearch::RrfRows::RANK_KEYS,
                 RrfSql::SOURCES.to_h { |name, source| [name.to_s, source.rank_key] })
  end

  def test_single_ranks_rows_by_position_with_the_raw_score
    vector   = Explanation.single([{ 'id' => 1, 'similarity' => 0.9 }, { 'id' => 2, 'similarity' => 0.4 }], :vector)
    fulltext = Explanation.single([{ 'id' => 1, 'rank' => 1.2 }], 'fulltext')

    assert_equal([{ 'strategy' => 'vector', 'searches' => { 'vector' => { 'rank' => 1, 'score' => 0.9, 'score_name' => 'similarity' } },
                    'rrf_score' => nil, 'adjustments' => [] },
                  { 'strategy' => 'vector', 'searches' => { 'vector' => { 'rank' => 2, 'score' => 0.4, 'score_name' => 'similarity' } },
                    'rrf_score' => nil, 'adjustments' => [] }], vector.map { it['explain'] })
    assert_equal({ 'fulltext' => { 'rank' => 1, 'score' => 1.2, 'score_name' => 'text_rank' } }, fulltext.first['explain']['searches'])
  end

  def test_single_explains_rows_no_search_found_with_no_searches
    explain = Explanation.single([{ 'id' => 1 }], :recent).first['explain']

    assert_equal ['recent', {}], explain.values_at('strategy', 'searches')
  end

  def test_candidates_are_explained_by_the_score_column_they_carry
    vector   = Explanation.candidates([{ 'id' => 1, 'similarity' => 0.9 }])
    fulltext = Explanation.candidates([{ 'id' => 1, 'rank' => 1.2, 'match_type' => 'tsvector' }])
    recent   = Explanation.candidates([{ 'id' => 1 }])

    assert_equal(%w[vector fulltext recent], [vector, fulltext, recent].map { it.first['explain']['strategy'] })
    assert_equal({ 'fulltext' => { 'rank' => 1, 'score' => 1.2, 'score_name' => 'text_rank' } }, fulltext.first['explain']['searches'])
    assert_empty recent.first['explain']['searches']
    assert_empty Explanation.candidates([])
    assert_equal(%w[vector fulltext recent],
                 [{ 'similarity' => 1 }, { 'rank' => 1 }, {}].map { Explanation.strategy_of(it) })
  end

  def test_only_true_asks_for_an_explanation
    assert_same Explanation, Explanation.for(true)
    [false, nil, 'true', 1].each { assert_same Explanation::Unexplained, Explanation.for(it) }
  end

  def test_unexplained_hands_the_rows_back
    rows = [ROW]
    off  = Explanation::Unexplained

    assert_same rows, off.hybrid(rows)
    assert_same rows, off.hybrid(rows, sources: {})
    assert_same rows, off.single(rows, :vector)
    assert_same rows, off.candidates(rows)
    assert_same rows, off.adjusted(rows, 'relevance', 'relevance')
  end

  def test_unexplained_answers_every_call_the_explanation_does
    shared = %i[hybrid single candidates adjusted]

    assert_equal shared, shared & Explanation::Unexplained.singleton_methods
    assert_equal shared, shared & Explanation.singleton_methods
  end

  def test_adjusted_appends_the_stage_to_explained_rows_only
    explained = Explanation.single([{ 'id' => 1, 'similarity' => 0.9, 'relevance' => 7.5 }], :vector)
    plain     = { 'id' => 2, 'relevance' => 3.0 }

    first, second = Explanation.adjusted([*explained, plain], 'relevance', 'relevance')
    twice = Explanation.adjusted([first.merge('boost' => 2)], 'boost', 'boost').first

    assert_equal [{ 'stage' => 'relevance', 'score' => 7.5 }], first['explain']['adjustments']
    assert_same plain, second
    assert_equal [{ 'stage' => 'relevance', 'score' => 7.5 }, { 'stage' => 'boost', 'score' => 2 }], twice['explain']['adjustments']
  end

  def test_the_rows_given_are_not_changed
    rows = [ROW]
    explained = Explanation.single(Explanation.hybrid(rows), :vector)
    Explanation.adjusted(explained, 'relevance', 'relevance')

    refute ROW.key?('explain')
    assert_empty explained.first['explain']['adjustments']
    assert_equal ROW, explained.first.except('explain')
  end
end

# The explain option on its way in (HTM::RecallQuery, HTM::InputValidator)
# and out (HTM::NodeView): no database
class RecallExplainOptionTest < Minitest::Test
  def test_explain_is_off_by_default_and_changes_nothing
    query = HTM::RecallQuery.build('topic', strategy: :hybrid)

    refute query.explain
    refute query.raw
    refute query.search_kwargs.key?(:explain)
    assert_empty query.explain_kwargs
  end

  def test_explain_is_passed_to_the_search_and_returns_node_hashes
    %i[fulltext vector hybrid].each do |strategy|
      query = HTM::RecallQuery.build('topic', strategy:, explain: true)

      assert query.search_kwargs[:explain], strategy
      assert query.raw, strategy
    end
    assert HTM::RecallQuery.build('topic', with_relevance: true, explain: true).search_kwargs[:explain]
  end

  def test_explain_must_be_true_or_false
    [nil, 'true', 1, :yes].each do |value|
      error = assert_raises(HTM::ValidationError) { HTM::RecallQuery.build('topic', explain: value) }

      assert_equal 'explain must be true or false', error.message
    end
  end

  def test_boolean_validator_returns_the_value
    assert HTM::InputValidator.boolean!(true, 'flag')
    refute HTM::InputValidator.boolean!(false, 'flag')
  end

  def test_every_search_recall_runs_takes_explain
    searches = %i[search search_fulltext search_hybrid search_with_relevance]

    searches.each do |name|
      keywords = defined_method(HTM::LongTermMemory, name).parameters.map(&:last)

      assert_includes keywords, :explain, name
    end
  end

  def test_recall_options_pass_explain_only_when_true
    refute HTM::NodeView.recall_options(limit: 5, strategy: 'hybrid')[:explain]
    refute HTM::NodeView.recall_options(limit: 5, strategy: 'hybrid', explain: 'yes')[:explain]
    assert HTM::NodeView.recall_options(limit: 5, strategy: 'hybrid', explain: true)[:explain]
  end

  def test_recall_entry_carries_the_explain_hash_when_present
    node = Struct.new(:id, :tags, :metadata, :occurred_at, :occurred_until, :created_at, :epistemic_status, :confidence)
                 .new(1, [], {}, nil, nil, Time.now, 'asserted', nil)
    explain = { 'strategy' => 'vector', 'searches' => {}, 'rrf_score' => nil, 'adjustments' => [] }

    assert_same explain, HTM::NodeView.recall_entry({ 'content' => 'x', 'explain' => explain }, node, [])[:explain]
    refute HTM::NodeView.recall_entry({ 'content' => 'x' }, node, []).key?(:explain)
  end
end

# recall(explain: true) against the database, with the mock embeddings of test_helper
class RecallExplainTest < Minitest::Test
  include ExactNeighbors
  include EntityTestSupport

  STRATEGIES = %i[fulltext vector hybrid].freeze

  # What recall searches for unless a test says otherwise
  QUERY = 'sparsevec index limits'

  def setup
    super
    @htm    = HTM.new(robot_name: "recall-explain-#{@marker}")
    @alice  = entity('Alice Chen')
    @both   = @htm.remember("Sparsevec index limits for travel #{@marker}")
    @hers   = @htm.remember("Quarterly budget review #{@marker}")
    HTM::Models::NodeEntity.link(node_id: @hers, entity_id: @alice.id, surface_text: @alice.name)
    # Stored without an embedding, so vector search cannot find it
    @textual = node('Sparsevec index limits again').id
    embed_as_the_query(@both, @hers)
    @htm.long_term_memory.clear_cache!
  end

  def teardown
    HTM::Models::Robot.where(name: "recall-explain-#{@marker}").delete if database_available? && @marker
    super
  end

  def test_no_explain_key_unless_asked
    STRATEGIES.each do |strategy|
      rows = @htm.recall("sparsevec index limits #{@marker}", strategy:, raw: true, limit: 50)

      refute_empty rows, strategy
      assert(rows.none? { it.key?('explain') }, strategy)
    end
    assert(@htm.recall("sparsevec #{@marker}", with_relevance: true, raw: true).none? { it.key?('explain') })
  end

  def test_explain_adds_only_the_explain_key
    STRATEGIES.each do |strategy|
      plain     = recall(strategy)
      explained = recall(strategy, explain: true)

      assert_equal plain.map { it['id'] }, explained.map { it['id'] }, strategy
      assert_equal plain.map(&:keys), explained.map { it.keys - ['explain'] }, strategy
      assert(explained.all? { it['explain']['strategy'] == strategy.to_s }, strategy)
    end
  end

  def test_hybrid_explains_a_node_found_by_several_searches
    row = mine(recall(:hybrid, explain: true))[@both]
    explain = row['explain']

    assert_equal %w[fulltext vector], explain['searches'].keys
    assert_equal row['sources'].sort, explain['searches'].keys.sort
    assert_equal [row['fulltext_rank'], row['text_rank'], 'text_rank'],
                 explain['searches']['fulltext'].values_at('rank', 'score', 'score_name')
    assert_equal [row['vector_rank'], row['similarity'], 'similarity'], explain['searches']['vector'].values_at('rank', 'score', 'score_name')
    assert_equal row['rrf_score'], explain['rrf_score']
    assert_in_delta row['rrf_score'], explain['searches'].values.sum { it['rrf_term'] }, 1e-9
    assert_equal(['rerank'], explain['adjustments'].map { it['stage'] })
  end

  def test_hybrid_explains_a_node_found_by_exactly_one_search
    rows = mine(recall(:hybrid, explain: true))
    textual = rows[@textual]['explain']

    assert_equal ['fulltext'], textual['searches'].keys
    assert_equal rows[@textual]['fulltext_rank'], textual['searches']['fulltext']['rank']
    assert_in_delta textual['rrf_score'], textual['searches']['fulltext']['rrf_term'], 1e-9
    assert_equal ['vector'], rows[@hers]['explain']['searches'].keys
  end

  def test_hybrid_explains_the_entity_search
    row = mine(recall(:hybrid, "budget #{@alice.name}", explain: true))[@hers]

    assert_includes row['explain']['searches'].keys, 'entities'
    assert_equal({ 'rank' => 1, 'score' => 1, 'score_name' => 'entity_matches', 'rrf_term' => 1.0 / 61 },
                 row['explain']['searches']['entities'])
  end

  def test_the_entity_search_is_explained_alike_with_rarity_weighting_on_and_off
    entries = [true, false].map do |weighting|
      HTM.configure { it.entity.rarity_weighting = weighting }
      mine(recall(:hybrid, "budget #{@alice.name}", explain: true))[@hers]['explain']['searches']['entities']
    end

    assert_equal entries.first, entries.last
    assert_equal [1, 1, 'entity_matches'], entries.first.values_at('rank', 'score', 'score_name')
  end

  def test_vector_and_fulltext_explain_in_the_reduced_form
    { vector: 'similarity', fulltext: 'rank' }.each do |strategy, score_column|
      rows = recall(strategy, explain: true)

      rows.each.with_index(1) do |row, rank|
        assert_equal({ 'strategy' => strategy.to_s, 'rrf_score' => nil, 'adjustments' => [],
                       'searches' => { strategy.to_s => { 'rank' => rank, 'score' => row[score_column].to_f,
                                                          'score_name' => strategy == :vector ? 'similarity' : 'text_rank' } } },
                     row['explain'])
      end
    end
  end

  def test_relevance_is_recorded_as_an_adjustment
    rows = @htm.recall(QUERY, with_relevance: true, explain: true, limit: 50)

    refute_empty rows
    rows.each do |row|
      assert_equal 'fulltext', row['explain']['strategy']
      assert_equal [{ 'stage' => 'relevance', 'score' => row['relevance'] }], row['explain']['adjustments']
      assert_equal 'text_rank', row['explain']['searches']['fulltext']['score_name']
    end
    assert_equal rows.size, rows.map { it['explain']['searches']['fulltext']['rank'] }.uniq.size
  end

  def test_explain_returns_node_hashes_and_plain_recall_still_returns_strings
    assert(@htm.recall("sparsevec #{@marker}", explain: true).all? { it.is_a?(Hash) && it['explain'] })
    assert(@htm.recall("sparsevec #{@marker}").all?(String))
  end

  def test_explained_rows_do_not_leak_into_the_cache
    STRATEGIES.each do |strategy|
      recall(strategy, explain: true)

      assert(recall(strategy).none? { it.key?('explain') }, strategy)
    end
  end

  def test_history_rows_are_not_explained
    newer = @htm.remember("Sparsevec index limits were raised #{@marker}", supersedes: @both, reason: 'raised')
    rows  = mine(recall(:fulltext, include_history: true, explain: true))

    assert rows[newer]['explain']
    assert rows[@both]['history_note']
    refute rows[@both].key?('explain')
  end

  def test_recall_entries_carry_the_explanation
    rows = recall(:hybrid, explain: true)
    entries = HTM::NodeView.recall_entries(rows)

    assert_equal(rows.map { it['explain'] }, entries.map { it[:explain] })
    assert(HTM::NodeView.recall_entries(recall(:hybrid)).none? { it.key?(:explain) })
  end

  def test_recall_rejects_an_explain_that_is_not_a_boolean
    assert_raises(HTM::ValidationError) { @htm.recall('travel', explain: 'yes') }
  end

  private

  # The default query leaves the marker out, so that trigram matching does not
  # find every node of the test
  def recall(strategy, query = QUERY, **)
    @htm.recall(query, strategy:, raw: true, limit: 200, **)
  end

  # Gives the nodes the query's own embedding, so vector search ranks them
  # first whatever else the database holds. The mock embeddings are random
  # (seeded by String#hash, which differs from one process to the next), and
  # recall keeps only the best-ranked rows, so a node vector search alone
  # finds could otherwise rank below nodes left by other tests.
  def embed_as_the_query(*node_ids)
    query = HTM::EmbeddingService.generate(QUERY)
    node_ids.each do |id|
      HTM::Models::Node[id].update(embedding: query[:storage_embedding], embedding_dimension: query[:dimension])
    end
  end

  # The rows of this test's nodes, by node id
  def mine(rows) = rows.select { [@both, @hers, @textual].include?(it['id']) || it['content'].include?(@marker) }.to_h { [it['id'], it] }
end
