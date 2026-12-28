# frozen_string_literal: true

require_relative 'narrowing_test_support'

# HTM#count and HTM#facets: totals and counts per value over every match (#193)
class FacetsTest < Minitest::Test
  include NarrowingTestSupport
  include ExactNeighbors

  # totals

  def test_the_total_is_of_every_match
    assert_equal 5, @htm.count
    assert_equal 3, @htm.count('amyloid')
    assert_equal 2, @htm.count('amyloid', tags: ['mesh:diseases'])
    assert_equal 0, @htm.count('zebra')
    assert_equal({ total: 3, total_is: :exact, capped: [] }, @htm.facets('amyloid'))
  end

  def test_fuzzy_matches_are_not_counted
    assert_equal 0, @htm.count('amyloyd')
    refute_empty @htm.recall('amyloyd', observe: false)
  end

  def test_ids_are_the_matches_latest_first
    assert_equal @ids.values_at(:diabetes, :dementia, :insulin), @htm.facets('amyloid', ids: true)[:ids]
    assert_empty @htm.facets('zebra', ids: true)[:ids]
  end

  # facets

  def test_tags_count_what_is_under_them
    assert_equal({ 'mesh:diseases' => 3, 'mesh:chemicals' => 2, 'mesh:chemicals:insulin' => 1, 'mesh:diseases:dementia' => 1,
                   'mesh:diseases:diabetes' => 1 },
                 @htm.facets(by: { tags: { under: 'mesh' } })[:tags])
    assert_equal ['mesh:diseases'], @htm.facets(by: { tags: { under: 'mesh', limit: 1 } })[:tags].keys
  end

  def test_a_depth_counts_one_level
    assert_equal({ 'mesh' => 4, 'topic' => 1 }, @htm.facets(by: { tags: { depth: 1 } })[:tags])
    assert_equal({ 'mesh:diseases' => 3, 'mesh:chemicals' => 2 }, @htm.facets(by: { tags: { under: 'mesh', depth: 1 } })[:tags])
    assert_equal({ 'mesh:diseases:dementia' => 1, 'mesh:diseases:diabetes' => 1 },
                 @htm.facets(by: { tags: { under: 'mesh:diseases', depth: 1 } })[:tags])
  end

  def test_metadata_values_keep_their_type_and_lists_count_each_value
    counts = @htm.facets(by: { metadata: %i[kind year authors open details missing] })[:metadata]

    assert_equal({ 'kind' => { 'review' => 3, 'trial' => 1 }, 'year' => { 2024 => 1, 2025 => 1 },
                   'authors' => { 'Chen' => 2, 'Okafor' => 1 }, 'open' => { true => 1 }, 'details' => {}, 'missing' => {} }, counts)
  end

  def test_a_metadata_key_may_have_its_own_limit
    assert_equal({ 'kind' => { 'review' => 3 } }, @htm.facets(by: { metadata: { kind: { limit: 1 } } })[:metadata])
    assert_equal %w[kind], @htm.facets(by: { metadata: 'kind' })[:metadata].keys
  end

  def test_a_value_twice_in_a_list_counts_once
    embed_queries
    HTM.config.tag_extractor = ->(*) { [] }
    @htm.remember('Twice', metadata: { authors: %w[Twin Twin] })

    assert_equal 1, @htm.facets('twice', by: { metadata: 'authors' }).dig(:metadata, 'authors', 'Twin')
  end

  def test_entities_and_their_types
    answer = @htm.facets(by: { entity_type: true, entities: true })

    assert_equal({ 'organization' => 2, 'person' => 2 }, answer[:entity_type])
    assert_equal({ 'Alice Chen' => 2, 'Globex' => 2 }, answer[:entities])
    assert_equal({ 'Globex' => 2 }, @htm.facets(by: { entities: { type: :organization } })[:entities])
  end

  def test_a_merged_entity_counts_for_the_one_it_was_merged_into
    HTM.config.tag_extractor = ->(*) { [] }
    embed_queries
    @htm.remember('A. Chen wrote again', entities: [{ name: 'A. Chen', type: :person }])
    @htm.merge_entities('A. Chen', into: 'Alice Chen')

    assert_equal 3, @htm.facets(by: { entities: { type: :person } }).dig(:entities, 'Alice Chen')
    assert_equal 3, @htm.count(entity: 'Alice Chen')
  end

  def test_time_counts_a_span_in_every_period_it_touches
    assert_equal({ 2022 => 1, 2023 => 1, 2024 => 2, 2025 => 2 }, @htm.facets(by: { time: :year })[:time])
    assert_equal({ '2023-12' => 1, '2024-01' => 1, '2024-03' => 1 },
                 @htm.facets(by: { time: :month }, timeframe: '2023-12-01..2024-12-31')[:time])
    assert_equal({ '2022-05-05' => 1 }, @htm.facets('nothing', by: { time: :day })[:time])
  end

  def test_time_reads_the_axis_and_the_zone_asked_for
    assert_equal [5], @htm.facets(by: { time: :year }, time_axis: :recorded)[:time].values

    embed_queries
    HTM.config.tag_extractor = ->(*) { [] }
    @htm.remember('Fireworks', occurred_at: Time.utc(2020, 1, 1, 0, 30))

    assert_equal [2020], @htm.facets('fireworks', by: { time: { by: :year, zone: 'UTC' } })[:time].keys
    assert_equal [2019], @htm.facets('fireworks', by: { time: { by: :year, zone: 'America/Chicago' } })[:time].keys
  end

  # Every count is the total of the search narrowed to that value
  def test_a_count_is_the_total_after_choosing_it
    answer = @htm.facets('amyloid', by: { tags: true, metadata: %w[kind authors year], entity_type: true, entities: true, time: :year })
    narrowed = {
      tags: ->(value) { { tags: [value] } }, entity_type: ->(value) { { entity_type: value } }, entities: ->(value) { { entity: value } },
      time: ->(value) { { timeframe: "#{value}-01-01..#{value}-12-31" } }
    }

    narrowed.each { |facet, filter| assert_counts(answer[facet], filter) }
    answer[:metadata].each { |key, counts| assert_counts(counts, ->(value) { { metadata: { key => value } } }) }
  end

  # The same, started from every kind of filter. A value is chosen beside the
  # filters already on; of entity_type and time, which cannot be combined, it
  # takes the place of the one before.
  def test_a_count_is_the_total_after_choosing_it_whatever_is_on_already
    STARTS.each do |on|
      [[], %i[tags metadata entity_type entities time]].each do |except|
        answer = @htm.facets(nil, by: EVERYTHING, except:, **on)
        chosen(on, except).each do |facet, filter|
          answer[facet].each do |value, count|
            assert_equal count, @htm.count(nil, **filter.call(value)), "#{facet} #{value.inspect} after #{on} except #{except}"
          end
        end
      end
    end
  end

  def test_an_entity_type_filter_offers_only_the_names_it_finds
    assert_equal({ 'Globex' => 2 }, @htm.facets(entity_type: :organization, by: { entities: true })[:entities])
    assert_equal({ 'person' => 2 }, @htm.facets(entity: 'Alice Chen', by: { entity_type: true })[:entity_type])
  end

  def test_a_relaxed_type_looks_the_names_up_again
    options = { entity: 'Alice Chen', entity_type: :organization, by: { entity_type: true } }

    assert_equal [0, {}], @htm.facets(**options).values_at(:total, :entity_type)
    assert_equal [0, { 'person' => 2 }], @htm.facets(except: :entity_type, **options).values_at(:total, :entity_type)
  end

  def test_an_entity_named_by_its_id_is_of_any_type
    id = HTM.with_namespace(@namespace) { HTM::Models::Entity.named('Alice Chen').get(:id) }

    assert_equal({ 'person' => 2, 'organization' => 1 }, @htm.facets(entity: id, by: { entity_type: true })[:entity_type])
    assert_equal 1, @htm.count(entity: id, entity_type: :organization)
    assert_equal({ 'person' => 2 }, @htm.facets(entity: 'Alice Chen', by: { entity_type: true })[:entity_type], 'not the cached one')
  end

  def test_a_name_shared_by_two_types_counts_what_the_name_finds
    remembered('Mercury is a planet', entities: [{ name: 'Mercury', type: :location }])
    remembered('Mercury is an element', entities: [{ name: 'Mercury', type: :product }])

    assert_equal 2, @htm.facets(by: { entities: { type: :product } }).dig(:entities, 'Mercury')
    assert_equal 2, @htm.count(entity: 'Mercury')
    assert_equal 1, @htm.facets(entity_type: :product, by: { entities: true }).dig(:entities, 'Mercury')
    assert_equal({ 'location' => 1, 'product' => 1 }, @htm.facets(entity: 'Mercury', by: { entity_type: true })[:entity_type])
  end

  # zones

  def test_time_is_counted_on_the_clock_a_timeframe_is_read_on
    in_zone('Europe/Berlin') do
      remembered('Fireworks', occurred_at: Time.new(2021, 1, 1))

      assert_equal({ 2021 => 1 }, @htm.facets('fireworks', by: { time: :year })[:time])
      assert_equal({ '2021-01-01' => 1 }, @htm.facets('fireworks', by: { time: :day })[:time])
      assert_equal 1, @htm.count('fireworks', timeframe: '2021-01-01..2021-12-31')
    end
    in_zone('America/New_York') { assert_equal({ 2020 => 1 }, @htm.facets('fireworks', by: { time: :year })[:time]) }
  end

  def test_an_unknown_zone_is_refused
    ['Mars/Phobos', 'Foo5', "UTC'", '', 5].each do |zone|
      assert_raises(HTM::ValidationError, zone.inspect) { @htm.facets(by: { time: { by: :year, zone: } }) }
    end
    assert_equal 1, @htm.facets(by: { time: { by: :year, zone: 'europe/berlin' } }).dig(:time, 2022)
  end

  # except
  # except

  def test_a_facet_may_ignore_its_own_filter
    options = { by: { metadata: %w[kind journal], tags: { depth: 1, under: 'mesh' } }, metadata: { kind: 'trial' }, tags: ['mesh:chemicals'] }

    assert_equal({ 'trial' => 1 }, @htm.facets(**options).dig(:metadata, 'kind'))

    relaxed = @htm.facets(except: %i[metadata tags], **options)

    assert_equal 1, relaxed[:total]
    assert_equal({ 'review' => 1, 'trial' => 1 }, relaxed.dig(:metadata, 'kind'))
    assert_equal({ 'Pediatrics' => 1 }, relaxed.dig(:metadata, 'journal'), 'the filter on another key stays')
    assert_equal({ 'mesh:chemicals' => 1, 'mesh:diseases' => 1 }, relaxed[:tags])
  end

  def test_entities_types_and_time_can_be_ignored_too
    options = { by: { entities: true, entity_type: true, time: :year }, entity: 'Globex', entity_type: :organization, timeframe: '2024-01-01..2024-12-31' }

    assert_equal [2, { 'Globex' => 2 }, { 'organization' => 2 }, { 2023 => 1, 2024 => 2 }],
                 @htm.facets(except: %i[time entities entity_type], **options).values_at(:total, :entities, :entity_type, :time)
  end

  def test_a_relaxed_facet_offers_what_the_other_filters_leave
    assert_equal({ 'Alice Chen' => 2, 'Globex' => 2 }, @htm.facets(entity: 'Globex', except: :entities, by: { entities: true })[:entities])
    assert_equal({ 'person' => 2, 'organization' => 2 },
                 @htm.facets(entity_type: :organization, except: :entity_type, by: { entity_type: true })[:entity_type])
  end

  # strategies

  def test_a_vector_match_is_what_is_close_enough
    embed_queries

    assert_equal %i[dementia diabetes insulin], matched('amyloid', strategy: :vector)
    assert_equal %i[bare dementia diabetes diseases insulin], matched('amyloid', strategy: :vector, min_similarity: 0.0)
    assert_equal %i[dementia], matched('amyloid', strategy: :vector, tags: ['topic'])
  end

  def test_a_vector_match_says_when_it_was_capped
    embed_queries
    with_cap(2) do
      assert_equal [2, :capped], @htm.facets('amyloid', strategy: :vector).values_at(:total, :total_is)
      assert_equal [1, :exact], @htm.facets('amyloid', strategy: :vector, tags: ['topic']).values_at(:total, :total_is)
    end
  end

  def test_a_cap_that_keeps_every_match_is_not_one
    embed_queries

    with_cap(3) { assert_equal [3, :exact], @htm.facets('amyloid', strategy: :vector).values_at(:total, :total_is) }
  end

  def test_a_facet_says_when_its_own_matches_were_capped
    embed_queries
    options = { strategy: :vector, tags: ['topic'], by: { tags: true, metadata: 'kind' } }

    with_cap(2) do
      assert_equal [1, :exact, [:tags]], @htm.facets('amyloid', except: :tags, **options).values_at(:total, :total_is, :capped)
      assert_equal [1, :exact, []], @htm.facets('amyloid', **options).values_at(:total, :total_is, :capped)
      assert_equal [2, :capped, %i[tags metadata]], @htm.facets('amyloid', **options, tags: []).values_at(:total, :total_is, :capped)
    end
  end

  # When the index gives up is up to PostgreSQL, so here the scan is one that always does
  def test_a_scan_that_gives_up_early_is_reported
    embed_queries
    scan_stops_after(1) do
      answer = @htm.facets('amyloid', strategy: :vector, by: { metadata: 'kind' })

      assert_equal [1, :capped, [:metadata]], answer.values_at(:total, :total_is, :capped)
    end
  end

  def test_matches_may_be_missing_only_when_all_seen_are_close_and_there_are_others
    with_cap(3) do
      { [[], 0] => false, [[], 2] => true, # nothing to see; nothing seen of two
        [[0.1, 0.2], 2] => false, [[0.1, 0.2], 5] => true, # all seen; the scan gave up
        [[0.1, 0.9], 5] => false, [[0.9], 5] => false, # it came to one too far away
        [[0.1, 0.1, 0.2], 3] => false, [[0.1, 0.1, 0.2, 0.9], 9] => false, # as many as the cap, and no more
        [[0.1, 0.1, 0.2, 0.3], 4] => true, [[0.1, 0.1, 0.2, 0.3], 9] => true }.each do |(distances, all), capped| # more than the cap
        assert_equal capped, capped?(distances, all), "#{distances} of #{all}"
      end
    end
  end

  def test_hybrid_joins_words_closeness_and_named_entities_and_asks_no_tag_model
    embed_queries

    assert_equal %i[dementia diabetes insulin], matched('amyloid', strategy: :hybrid)
    assert_equal %i[dementia diabetes diseases], matched('Alice Chen registry', strategy: :hybrid, sources: %i[entities vector], tags: ['mesh:diseases'])
    assert_equal %i[dementia diabetes], matched('ask Alice Chen', strategy: :hybrid, sources: %i[fulltext entities tags])
  end

  def test_sources_that_cannot_match_find_nothing
    assert_equal 0, @htm.count('amyloid', strategy: :hybrid, sources: [:tags])
  end

  def test_a_query_without_an_embedding_matches_nothing
    HTM.config.embedding_generator = ->(_text) { [] }
    found = @htm.long_term_memory.count_facets(HTM::LongTermMemory::Matching.new(query: 'amyloid', strategy: :vector),
                                               embedding_service: Struct.new(:nothing) { def embed(_text) = nil }.new)

    assert_equal 0, found[:total]
  end

  # boundaries

  def test_another_namespace_is_neither_counted_nor_named
    other = HTM.new(robot_name: 'narrower', namespace: "#{@namespace}-other")
    by = { tags: true, metadata: 'journal', entities: true, entity_type: true, time: :year }

    assert_equal({ total: 0, total_is: :exact, capped: [], tags: {}, metadata: { 'journal' => {} }, entities: {}, entity_type: {}, time: {} }, other.facets(by:))
    assert_equal @htm.facets(by:), other.facets(by:, namespace: @namespace)
    assert_equal 5, other.count(namespace: [@namespace, other.namespace])
  end

  def test_forgotten_memories_are_not_counted
    @htm.forget(@ids[:dementia])

    assert_equal 2, @htm.count('amyloid')
  end

  def test_counting_writes_nothing
    sent = statements { @htm.facets('amyloid', by: { tags: true, metadata: 'kind' }, ids: true) }

    refute_empty sent
    assert(sent.all? { it.start_with?('SELECT', 'WITH') }, sent.inspect)
  end

  def test_a_changed_answer_does_not_change_the_cached_one
    @htm.facets(by: { tags: true })[:tags].clear

    refute_empty @htm.facets(by: { tags: true })[:tags]
  end

  # options

  def test_bad_options_are_refused
    [{ by: [:tags] }, { by: { colour: true } }, { by: { tags: { over: 'x' } } }, { by: { tags: { limit: 0 } } }, { by: { tags: { depth: 0 } } },
     { by: { time: :century } }, { by: { entity_type: 'person' } }, { except: :colour }, { ids: 'yes' }, { strategy: :magic },
     { min_similarity: 2 }, { timeframe: :auto }].each do |options|
      assert_raises(HTM::ValidationError, options.inspect) { @htm.facets(**options) }
    end
    assert_raises(ArgumentError) { @htm.count('amyloid', limit: 5) }
  end

  def test_a_facet_set_to_false_is_left_out
    assert_equal %i[total total_is capped], @htm.facets(by: { tags: false }).keys
  end

  def test_limits_are_capped
    assert_equal 1000, HTM::LongTermMemory::Facets::Reader.facets(tags: { limit: 5000 }).first.limit
  end

  def test_a_tag_is_counted_and_found_under_the_other_positions_of_its_term
    file_dementia_under('mesh:mental:dementia')
    by = { tags: { under: 'mesh', depth: 1 } }

    HTM::TagVocabulary.stub(:enabled?, true) do
      assert_equal 1, @htm.facets(by:).dig(:tags, 'mesh:mental')
      assert_equal %i[dementia], matched(tags: ['mesh:mental'])
    end
  end

  def test_without_a_vocabulary_a_tag_has_one_position
    file_dementia_under('mesh:mental:dementia')

    refute_includes @htm.facets(by: { tags: { under: 'mesh', depth: 1 } })[:tags], 'mesh:mental'
    assert_equal 0, @htm.count(tags: ['mesh:mental'])
  end

  def teardown
    HTM::Models::VocabularyTerm.where(vocabulary: @namespace).delete if @namespace
    super
  end

  EVERYTHING = { tags: true, metadata: %w[kind authors year journal], entity_type: true, entities: true, time: :year }.freeze

  STARTS = [
    {}, { tags: ['mesh:diseases'] }, { tags: %w[topic mesh:diseases:dementia], tag_match: :all }, { metadata: { kind: 'review' } }, { metadata: { authors: 'Chen' } },
    { entity: 'Alice Chen' }, { entity: 'Globex' }, { entity_type: :organization }, { entity_type: %i[person organization] },
    { entity: 'Alice Chen', entity_type: :organization }, { entity: 'Globex', entity_type: :organization },
    { entities: ['Alice Chen', 'Globex'], entity_match: :all }, { timeframe: '2024-01-01..2024-12-31' }, { timeframe: '2024-01-05..2025-06-30' }
  ].freeze

  private

  # Makes the tag mesh:diseases:dementia a term that is also filed at +path+
  def file_dementia_under(path)
    HTM::Models::VocabularyTerm.dataset.insert(vocabulary: @namespace, external_id: 'D1', label: 'Dementia', path: 'mesh:diseases:dementia',
                                               extra_paths: Sequel.pg_array([path], :text))
    term = HTM::Models::VocabularyTerm.first(vocabulary: @namespace)
    HTM.with_namespace(@namespace) { HTM::Models::Tag.where(name: 'mesh:diseases:dementia').update(vocabulary_term_id: term.id) }
  end

  # What a search asks for once a value of each facet is chosen beside the filters +on+
  def chosen(on, except)
    base = ->(facet, *names) { except.include?(facet) ? on.except(*names) : on }
    {
      tags: ->(value) { both(base.call(:tags, :tags), tags: [value]) },
      entities: ->(value) { both(base.call(:entities, :entity, :entities, :entity_match), entities: [value]) },
      entity_type: ->(value) { on.merge(entity_type: value) },
      time: ->(value) { base.call(:time, :timeframe).merge(timeframe: within(on, except, value)) }
    }
  end

  # The filters +on+ and one more tag or entity, all of them required
  def both(on, tags: nil, entities: nil)
    return on.merge(tags: [*on[:tags], *tags], tag_match: :all) if tags

    on.merge(entities: [*on[:entities], *entities], entity_match: :all)
  end

  # The part of a year that the timeframe of the filters +on+ leaves
  def within(on, except, year)
    first, last = (on[:timeframe] unless except.include?(:time)).to_s.split('..')
    "#{[first, "#{year}-01-01"].compact.max}..#{[last, "#{year}-12-31"].compact.min}"
  end

  def remembered(text, **)
    embed_queries
    HTM.config.tag_extractor = ->(*) { [] }
    @htm.remember(text, **)
  end

  def in_zone(name)
    before = ENV.fetch('TZ', nil)
    ENV['TZ'] = name
    yield
  ensure
    ENV['TZ'] = before
  end

  # Whether matches are reported missing after a scan that saw these distances, of +all+ nodes there are
  def capped?(distances, all)
    seen   = "SELECT unnest(ARRAY[#{distances.join(', ')}]::float8[]) AS distance"
    select = HTM::LongTermMemory::MatchSql.new(min_similarity: 0.7, unfound: true)
                                          .send(:capped_select, 'seen', 'distance <= 0.3', "SELECT generate_series(1, #{all})")
    HTM.db.fetch("WITH seen AS (#{seen}) #{select}").get(:capped)
  end

  # Runs the block with a vector scan that sees the nearest +rows+ nodes only
  def scan_stops_after(rows)
    sql  = HTM::LongTermMemory::MatchSql
    scan = sql.instance_method(:scan)
    sql.send(:define_method, :scan) { |filters| "SELECT * FROM (#{scan.bind_call(self, filters)}) nearest ORDER BY distance LIMIT #{rows}" }
    yield
  ensure
    sql.send(:define_method, :scan, scan)
    sql.send(:private, :scan)
  end

  def assert_counts(counts, filter)
    refute_empty counts
    counts.each { |value, count| assert_equal count, @htm.count('amyloid', **filter.call(value)), value.inspect }
  end

  def with_cap(cap)
    constants = HTM::LongTermMemory::MatchSql
    before = constants::CAP
    constants.send(:remove_const, :CAP)
    constants.const_set(:CAP, cap)
    yield
  ensure
    constants.send(:remove_const, :CAP)
    constants.const_set(:CAP, before)
  end

  # The SQL statements the block sends
  def statements
    lines  = []
    logger = Logger.new(StringIO.new)
    logger.formatter = ->(_severity, _time, _program, message) { (lines << message.sub(/\A\([\d.]+s\) /, '')).then { '' } }
    HTM.db.loggers << logger
    yield
    lines
  ensure
    HTM.db.loggers.delete(logger)
  end
end
