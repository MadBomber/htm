# frozen_string_literal: true

require_relative 'test_helper'
require_relative '../lib/atlas/search'

class AtlasSearchTest < Minitest::Test
  # Remembers what it was asked and gives the rows, or raises them
  class FakeHtm
    attr_reader :asked

    def initialize(rows) = (@rows, @asked = rows, [])

    def recall(query, **options)
      @asked << [query, options]
      @rows.is_a?(Exception) ? raise(@rows) : @rows
    end
  end

  def data = @data ||= AtlasTestRows.dataset

  def search(rows = [], **given)
    @htm = FakeHtm.new(rows)
    Atlas::Search.new({ 'q' => 'leukemia' }.merge(given.transform_keys(&:to_s)), data, memory: ->(_strategy, &block) { block.call(@htm) })
  end

  def options(strategy = :hybrid, **given)
    search(**given).column(strategy)
    @htm.asked.last.last
  end

  def row(id, **more) = { 'id' => id, 'explain' => { 'searches' => {}, 'rrf_score' => nil } }.merge(more.transform_keys(&:to_s))

  def test_a_question_is_needed
    [nil, '', '  '].each { |q| assert_raises(Atlas::Search::Refused) { search(q:) } }
    assert_raises(Atlas::Search::Refused) { search(q: 'a' * 1001) }
  end

  def test_what_htm_cannot_read_is_refused_before_anything_is_asked
    { timeframe: 'flurb', status: 'sure', min_confidence: 'high', now: 'soonish' }.each do |name, value|
      assert_raises(Atlas::Search::Refused, name) { search(name => value) }
    end
    assert_empty @htm.asked
  end

  def test_a_name_that_is_not_text_is_refused
    assert_raises(Atlas::Search::Refused) { search(entity: 5) }
  end

  def test_nothing_but_the_question_gives_no_filters
    assert_equal({ explain: true, raw: true, strategy: :hybrid, limit: 10 }, options(scope: 'everything', entity: '', timeframe: ''))
  end

  def test_scopes
    assert_equal({ 'source' => 'pubmed' }, options(scope: 'articles')[:metadata])
    assert_equal 'extracted', options(scope: 'propositions', status: 'asserted')[:status]
    assert_nil options(scope: 'nonsense')[:metadata]
  end

  def test_an_entity_is_known_by_any_of_its_names
    assert_equal 1, options(entity: 'Blood Cancer')[:entity]
    assert_equal 'unicorn', options(entity: 'unicorn')[:entity]
    assert_equal 'unicorn', search(entity: 'unicorn').plan[:unknown_entity]
    assert_nil search(entity: 'GATA1').plan[:unknown_entity]
  end

  def test_only_hybrid_search_is_reranked
    assert_equal false, options(rerank: 'off')[:rerank]
    refute options(:vector, rerank: 'off').key?(:rerank)
    refute options(rerank: 'on', branch: 'diseases', branch_mode: 'prefer').key?(:rerank), 'HTM refuses it together with relevance'
  end

  def test_one_branch_is_kept_by_reading_more_and_leaving_out_the_rest
    found = search([row(2), row(1), row(11)], branch: 'diseases:neoplasms').column(:fulltext)[:found]

    assert_equal Atlas::Search::WIDE, @htm.asked.last.last[:limit]
    assert_equal [1, 11], found.map { it[:id] }
  end

  def test_a_preferred_branch_goes_to_htm
    given = options(branch: 'diseases:neoplasms', branch_mode: 'prefer')

    assert_equal ['diseases:neoplasms'], given[:query_tags]
    assert given[:with_relevance]
    assert_equal 10, given[:limit]
  end

  def test_the_plan_says_which_time_htm_read
    plan = search(q: 'leukemia last year', timeframe: 'auto', now: '2024-06-01').plan

    assert_equal 'leukemia', plan[:searched]
    assert plan[:from].start_with?('2023-01-01')
    assert plan[:to].start_with?('2023-12-31')
    assert_includes plan[:call], 'timeframe: :auto'
  end

  def test_a_row_says_what_each_search_gave_it
    explain = { 'searches' => { 'fulltext' => { 'rank' => 1, 'score' => 1.5, 'rrf_term' => 1 / 61.0 }, 'vector' => { 'rank' => 4, 'score' => 0.7, 'rrf_term' => 1 / 64.0 } },
                'rrf_score' => (1 / 61.0) + (1 / 64.0) }
    found = search.present([row(11, explain:, rerank_factor: 0.976, collapsed: [{ 'id' => 1 }])]).first

    assert_equal ['proposition', 1, 'Trisomy and leukemia'], found.values_at(:kind, :article_id, :title)
    assert_equal({ rank: 1, score: 1.5, points: 16.39 }, found[:searches]['fulltext'])
    assert_in_delta 32.02, found[:points]
    assert_in_delta(-2.4, found[:adjusted])
    assert_equal [1], found[:stands_for]
  end

  def test_a_memory_that_is_no_articles_is_left_out
    assert_empty search.present([row(999)])
  end

  def test_a_search_that_fails_says_what_is_missing
    { HTM::EmbeddingError.new('refused') => HTM.config.embedding.model, HTM::TagError.new('refused') => HTM.config.tag.model }.each do |error, model|
      answer = search(error).column(:hybrid)

      assert_empty answer[:found]
      assert_includes answer[:error], model
    end
  end

  def test_the_branches_offered_are_those_in_use
    branches = Atlas::Search.branches(data, least: 1)

    assert_equal ['diseases', 'diseases:down-syndrome', 'diseases:neoplasms'], branches.map { it[:path] }
    assert_equal 2, branches.first[:articles]
    assert_equal 'Neoplasms', Atlas::Search.named(branches, ->(_) { { 'diseases:down-syndrome' => { label: 'Down Syndrome' } } }).last[:label]
  end
end

class AtlasSearchRouteTest < Minitest::Test
  include Rack::Test::Methods

  def app = Atlas::App
  def setup = Atlas::Dataset.instance_variable_set(:@current, AtlasTestRows.dataset)
  def teardown = Atlas::Dataset.instance_variable_set(:@current, nil)

  def test_a_bad_question_is_answered_with_what_is_wrong
    ['{}', '[]', 'nonsense', '{"q":"sleep","timeframe":"flurb"}'].each do |body|
      post '/api/search', body, 'CONTENT_TYPE' => 'application/json'

      assert_equal 400, last_response.status, body
      refute_empty JSON.parse(last_response.body)['error']
    end
  end
end
