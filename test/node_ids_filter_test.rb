# frozen_string_literal: true

require_relative 'narrowing_test_support'

# node_ids: of recall, count and facets: only memories that were chosen before
class NodeIdsFilterTest < Minitest::Test
  include NarrowingTestSupport

  # [topic, options] of each way to search
  SEARCHES = {
    browse: [nil, {}],
    fulltext: ['amyloid', {}],
    vector: ['amyloid', { strategy: :vector }],
    hybrid: ['amyloid', { strategy: :hybrid, sources: %i[fulltext vector entities relationships] }],
    relevance: ['amyloid', { strategy: :fulltext, with_relevance: true }],
    relevance_by_vector: ['amyloid', { strategy: :vector, with_relevance: true }]
  }.freeze

  def test_every_search_keeps_to_the_chosen_memories
    embed_queries
    each_search do |name, topic, options|
      assert_equal %i[dementia insulin], recalled(topic, node_ids: ids(:dementia, :insulin), **options).sort, name
    end
  end

  # The best of the others would fill the page, were they left out only afterwards
  def test_the_limit_counts_among_the_chosen_memories
    embed_queries
    each_search do |name, topic, options|
      all  = recalled(topic, node_ids: @ids.values, **options)
      last = all.last

      assert_operator all.size, :>, 1, name
      assert_equal [last], recalled(topic, node_ids: ids(last), limit: 1, **options), name
    end
  end

  def test_an_empty_list_matches_nothing
    embed_queries
    each_search { |name, topic, options| assert_empty recalled(topic, node_ids: [], **options), name }

    assert_equal 0, @htm.count(node_ids: [])
    assert_equal 0, @htm.count('amyloid', node_ids: [])
  end

  def test_nil_filters_nothing
    assert_equal recalled('amyloid'), recalled('amyloid', node_ids: nil)
    assert_equal @ids.size, @htm.count(node_ids: nil)
    assert_raises(HTM::ValidationError) { @htm.recall(nil, node_ids: nil) }
  end

  def test_it_joins_the_other_filters
    chosen = ids(:dementia, :diabetes, :bare)

    assert_equal %i[dementia], recalled(nil, node_ids: chosen, metadata: { kind: 'review' })
    assert_equal %i[dementia diabetes], recalled(nil, node_ids: chosen, tags: ['mesh:diseases']).sort
    assert_empty recalled(nil, node_ids: ids(:bare), entity: 'Globex')
  end

  def test_count_and_facets
    embed_queries
    chosen = ids(:dementia, :insulin, :bare)
    answer = @htm.facets('amyloid', node_ids: chosen, ids: true, by: { metadata: 'kind', tags: { under: 'mesh', depth: 1 } }, except: :tags, tags: ['mesh:diseases'])

    assert_equal 2, @htm.count('amyloid', node_ids: chosen)
    assert_equal 2, @htm.count('amyloid', node_ids: chosen, strategy: :vector)
    assert_equal ids(:dementia), answer[:ids]
    assert_equal({ 'kind' => { 'review' => 1 } }, answer[:metadata])
    assert_equal({ 'mesh:diseases' => 1, 'mesh:chemicals' => 1 }, answer[:tags], 'except: turned the wrong filter off')
  end

  def test_forgotten_unknown_and_foreign_memories_match_nothing
    foreign = HTM.new(robot_name: 'narrower', namespace: "#{@namespace}-other")
    HTM.config.tag_extractor = ->(*) { [] }
    embed_queries
    other = foreign.remember('Amyloid elsewhere')
    @htm.forget(@ids[:diabetes])
    asked = [other, *ids(:diabetes, :dementia), 2**62, 2**63, 10**30]

    assert_equal %i[dementia], recalled('amyloid', node_ids: asked)
    assert_equal 1, @htm.count(node_ids: asked)
    assert_equal([other], @htm.recall('amyloid', node_ids: asked - ids(:dementia), namespace: :all, raw: true, observe: false).map { it['id'] })
  end

  # Both lists are asked of one instance, whose cache holds the first answer
  def test_the_cache_tells_lists_apart_but_not_their_order
    assert_equal %i[dementia], recalled('amyloid', node_ids: ids(:dementia))
    assert_equal %i[insulin], recalled('amyloid', node_ids: ids(:insulin))
    assert_empty recalled('amyloid', node_ids: [])
    assert_equal key([1, 2]), key([2, 1, 2])
    assert_equal 5, [nil, [], [1], [1, 2], [12]].map { key(it) }.uniq.size
  end

  def test_thousands_of_ids_are_one_condition
    many = [*((10**12)..((10**12) + 20_000)), *ids(:insulin)]

    assert_equal %i[insulin], recalled('amyloid', node_ids: many)
    assert_equal 2, HTM::SearchFilters.build(node_ids: many).conditions.size
  end

  def test_what_is_no_id_is_refused
    [[0], [-1], ['x'], [nil], [1.5], false, { a: 1 }, (1..(HTM::InputValidator::MAX_CHOSEN_NODES + 1)).to_a].each do |wrong|
      assert_raises(HTM::ValidationError, wrong.inspect[0, 40]) { @htm.recall('amyloid', node_ids: wrong) }
    end
    assert_raises(HTM::ValidationError) { @htm.count(node_ids: ['1); DROP TABLE nodes']) }
  end

  def test_one_id_and_digits_are_taken
    assert_equal %i[insulin], recalled('amyloid', node_ids: @ids[:insulin])
    assert_equal %i[insulin], recalled('amyloid', node_ids: [@ids[:insulin].to_s])
  end

  def test_the_recall_log_keeps_the_number_of_ids
    assert_equal({ node_ids: { count: 2 } }, HTM::RecallQuery.build('topic', node_ids: [4, 7]).log_filters)
    assert_equal({ node_ids: { count: 0 } }, HTM::RecallQuery.build('topic', node_ids: []).log_filters)
    assert_empty HTM::RecallQuery.build('topic', node_ids: nil).log_filters
  end

  private

  def ids(*names) = @ids.values_at(*names)

  def key(list) = HTM::SearchFilters.build(node_ids: list).cache_key

  def each_search = SEARCHES.each { |name, (topic, options)| yield name.to_s, topic, options }
end
