# frozen_string_literal: true

require_relative 'narrowing_test_support'

# HTM#recall narrowed by tags and metadata values, without words, with
# chosen sources, and without leaving a trace (#193)
class NarrowingRecallTest < Minitest::Test
  include NarrowingTestSupport
  include ExactNeighbors

  # tags

  def test_a_tag_keeps_what_is_under_it
    assert_equal %i[dementia diabetes diseases], recalled(nil, tags: ['mesh:diseases']).sort
    assert_equal %i[dementia], recalled('amyloid', tags: ['mesh:diseases:dementia'])
    assert_empty recalled(nil, tags: ['mesh:dis'])
  end

  def test_any_or_all_of_several_tags
    tags = %w[mesh:diseases mesh:chemicals]

    assert_equal %i[dementia diabetes diseases insulin], recalled(nil, tags:).sort
    assert_equal %i[diabetes], recalled(nil, tags:, tag_match: :all)
  end

  def test_tags_filter_every_strategy
    embed_queries
    %i[fulltext vector hybrid].each do |strategy|
      sources = %i[fulltext vector entities] if strategy == :hybrid

      assert_equal %i[dementia], recalled('amyloid', strategy:, sources:, tags: ['topic']), strategy
    end
    assert_equal %i[dementia], recalled('amyloid', with_relevance: true, tags: ['topic'])
  end

  def test_an_unlinked_tag_no_longer_counts
    HTM.with_namespace(@namespace) do
      HTM::Models::NodeTag.where(node_id: @ids[:dementia]).update(deleted_at: Time.now)
    end

    assert_empty recalled(nil, tags: ['topic'])
  end

  def test_bad_tags_are_refused
    [{ tags: 'mesh' }, { tags: ['Mesh Terms'] }, { tags: ['mesh'], tag_match: :most }].each do |options|
      assert_raises(HTM::ValidationError, options.inspect) { @htm.recall(nil, **options) }
    end
  end

  # metadata

  def test_an_array_means_one_of_its_values
    assert_equal %i[dementia diabetes], recalled(nil, metadata: { journal: ['Cell Rep', 'Pediatrics'] }).sort
    assert_equal %i[dementia], recalled(nil, metadata: { journal: ['Cell Rep', 'Pediatrics'], kind: 'review' })
  end

  def test_a_stored_list_matches_by_what_it_holds
    assert_equal %i[dementia diabetes], recalled(nil, metadata: { authors: 'Chen' }).sort
    assert_equal %i[dementia], recalled(nil, metadata: { authors: %w[Okafor Nobody] })
    assert_equal %i[dementia], recalled(nil, metadata: { authors: [%w[Okafor Chen]] }), 'both of them'
  end

  def test_values_keep_their_type
    assert_equal %i[dementia], recalled(nil, metadata: { year: 2024 })
    assert_empty recalled(nil, metadata: { year: '2024' })
    assert_equal %i[diseases], recalled(nil, metadata: { open: true })
    assert_equal %i[diseases], recalled(nil, metadata: { details: { pages: 3 } })
  end

  def test_an_empty_list_of_values_is_refused
    assert_raises(HTM::ValidationError) { @htm.recall('amyloid', metadata: { journal: [] }) }
    assert_equal '(FALSE)', HTM::SqlBuilder.metadata_condition({ journal: [] })
  end

  def test_a_value_cannot_leave_its_literal
    assert_empty recalled(nil, metadata: { "x' OR 1=1 --" => ["?' OR TRUE --"] })
  end

  # no words

  def test_without_words_the_latest_come_first_and_no_model_is_asked
    %i[fulltext vector hybrid].each do |strategy|
      assert_equal %i[diabetes dementia insulin], recalled(' ', strategy:, metadata: { kind: %w[review trial] },
                                                                tags: %w[mesh:diseases:dementia mesh:diseases:diabetes mesh:chemicals])
    end
  end

  def test_without_words_the_limit_and_the_date_range_hold
    assert_equal %i[diseases], recalled(nil, timeframe: Date.new(2025, 1, 1)..Date.new(2025, 12, 31), limit: 1)
    assert_equal %i[dementia insulin], recalled(nil, timeframe: '2024-01-01..2024-12-31')
  end

  def test_a_range_of_dates_includes_its_last_day
    late = @htm.remember('Written in the evening', occurred_at: Time.new(2021, 12, 31, 20))

    rows = @htm.recall(nil, timeframe: Date.new(2021, 1, 1)..Date.new(2021, 12, 31), raw: true)

    assert_equal([late], rows.map { it['id'] })
    assert_empty @htm.recall(nil, timeframe: Date.new(2021, 1, 1)...Date.new(2021, 12, 31))
  end

  def test_neither_words_nor_filters_is_an_error
    [nil, '', '  '].each { |topic| assert_raises(HTM::ValidationError) { @htm.recall(topic) } }
    assert_raises(HTM::ValidationError) { @htm.recall(nil, timeframe: :auto) }
  end

  def test_a_topic_that_is_only_a_time_phrase_leaves_the_filter
    assert_equal %i[dementia], recalled('last month', timeframe: :auto, strategy: :vector, now: Time.new(2024, 4, 10))
  end

  def test_with_relevance_works_without_words
    rows = @htm.recall(nil, tags: ['topic'], with_relevance: true, strategy: :vector, raw: true)

    assert_equal %i[dementia], names(rows)
    assert_kind_of Float, rows.first['relevance']
  end

  def test_a_wordless_recall_explains_that_no_search_ran
    explain = @htm.recall(nil, tags: ['topic'], explain: true).first['explain']

    assert_equal ['recent', {}], explain.values_at('strategy', 'searches')
  end

  # sources

  def test_sources_without_tags_ask_no_model_about_the_topic
    embed_queries
    asked = []
    HTM.config.tag_extractor = ->(text, _ontology) { (asked << text).then { [] } }

    rows = @htm.recall('amyloid', strategy: :hybrid, sources: %i[fulltext vector], raw: true)

    assert_empty asked
    assert_equal %w[fulltext vector], rows.flat_map { it['sources'] }.uniq.sort
  end

  def test_sources_without_vector_do_not_embed_the_topic
    rows = @htm.recall('amyloid', strategy: :hybrid, sources: %w[fulltext], raw: true)

    assert_equal %i[dementia diabetes insulin], names(rows).sort
  end

  def test_sources_replace_the_disabled_ones_for_one_call
    HTM.config.search.disabled_sources = [:fulltext]
    embed_queries

    assert_equal [%w[fulltext]], @htm.recall('amyloid', strategy: :hybrid, sources: [:fulltext], raw: true).map { it['sources'] }.uniq
    assert_equal [%w[vector]], @htm.recall('amyloid', strategy: :hybrid, sources: [:vector], raw: true).map { it['sources'] }.uniq
  end

  def test_sources_are_refused_where_nothing_is_fused
    [{ strategy: :fulltext, sources: [:vector] }, { strategy: :hybrid, sources: [] }, { strategy: :hybrid, sources: [:web] },
     { strategy: :hybrid, with_relevance: true, sources: [:vector] }].each do |options|
      assert_raises(HTM::ValidationError, options.inspect) { @htm.recall('amyloid', **options) }
    end
  end

  # observe

  def test_a_look_leaves_no_trace
    HTM.config.recall_log.enabled = true
    @htm.clear_working_memory
    before = traces
    embed_queries

    @htm.recall('amyloid', observe: false)
    @htm.recall('amyloid', strategy: :vector, observe: false)
    @htm.recall('amyloid', strategy: :hybrid, sources: %i[fulltext vector], observe: false)
    @htm.recall('amyloid', with_relevance: true, observe: false)
    @htm.recall(nil, tags: ['mesh'], observe: false)

    assert_equal before, traces
    assert_equal 0, @htm.working_memory.node_count
  end

  def test_an_observed_recall_without_words_is_remembered
    HTM.config.recall_log.enabled = true
    @htm.clear_working_memory

    @htm.recall(nil, tags: ['topic'])

    assert_equal [@ids[:dementia]], @htm.working_memory.held(@ids.values)
    assert_equal 1, access_counts[@ids[:dementia]]
    assert_equal({ 'tags' => ['topic'] }, HTM.with_namespace(@namespace) { HTM::RecallLog.recent.first[:filters] })
  end

  def test_unobserved_ends_with_its_block
    memory = @htm.long_term_memory
    assert_raises(RuntimeError) { memory.unobserved { raise 'stop' } }

    memory.browse(filters: filters(tags: ['topic']))

    assert_equal 1, access_counts[@ids[:dementia]]
  end

  # cache

  def test_the_new_options_are_in_the_cache_key
    keys = [{}, { tags: ['a'] }, { tags: %w[a b] }, { tags: %w[a b], tag_match: :all }, { metadata: { a: %w[b c] } }]

    assert_equal keys.size, keys.map { filters(**it).cache_key }.uniq.size
  end

  def test_a_new_memory_shows_in_a_cached_look
    assert_equal 1, @htm.recall(nil, tags: ['topic']).size
    refuse = HTM.config.tag_extractor
    HTM.config.tag_extractor = ->(*) { [] }
    embed_queries
    @htm.remember('Another brain', tags: ['topic:brain'])
    HTM.config.tag_extractor = refuse

    assert_equal 2, @htm.recall(nil, tags: ['topic']).size
  end

  private

  def filters(**) = HTM.with_namespace(@namespace) { HTM::SearchFilters.build(**) }

  def access_counts = HTM.with_namespace(@namespace) { HTM::Models::Node.select_hash(:id, :access_count) }

  def traces
    HTM.with_namespace(@namespace) do
      [access_counts, HTM::Models::RecallLog.count, HTM::Models::Robot.select_hash(:id, :last_active),
       HTM::Models::RobotNode.where(node_id: @ids.values).select_order_map(%i[id working_memory])]
    end
  end
end
