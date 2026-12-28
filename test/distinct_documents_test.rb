# frozen_string_literal: true

require_relative 'narrowing_test_support'

# recall, count and facets with distinct: documents stored as several nodes
# are found, counted and paged as one each (#199)
class DistinctDocumentsTest < Minitest::Test
  include NarrowingTestSupport
  include ExactNeighbors

  # What the pieces of a document share: name => options of #remember
  DOCUMENTS = {
    'plaques' => { tags: %w[mesh:diseases:dementia], occurred_at: '2024-03-01',
                   metadata: { document_id: 'plaques', journal: 'Cell Rep', kind: 'review', year: 2024, authors: %w[Chen Okafor] },
                   entities: [{ name: 'Alice Chen', type: :person }] },
    'insulin' => { tags: %w[mesh:diseases:diabetes mesh:chemicals], occurred_at: '2025-06-01',
                   metadata: { document_id: 'insulin', journal: 'Pediatrics', kind: 'trial', year: 2025, authors: %w[Chen] },
                   entities: [{ name: 'Alice Chen', type: :person }, { name: 'Globex', type: :organization }] },
    7 => { tags: %w[mesh:chemicals], occurred_at: '2023-12-20', occurred_until: '2024-01-10',
           metadata: { document_id: 7, kind: 'review' }, entities: [{ name: 'Globex', type: :organization }] },
    'short' => { occurred_at: '2022-05-05', metadata: { document_id: 'short', kind: 'note' } }
  }.freeze

  # name of a piece => [document, text, what sets the piece apart]
  PIECES = {
    plaques_a: ['plaques', 'Plaques: the introduction'],
    plaques_b: ['plaques', 'Plaques: amyloid, amyloid and amyloid again'],
    plaques_c: ['plaques', 'Plaques: a word on amyloid among many other words that say little of it',
                { tags: %w[topic:brain], metadata: { kind: 'letter', authors: %w[Chen Silva] } }],
    insulin_a: ['insulin', 'Insulin: amyloid deposits'],
    insulin_b: ['insulin', 'Insulin: methods', { tags: %w[topic:brain], occurred_at: '2024-07-01' }],
    seven_a: [7, 'Seven: chemistry of amyloid fibrils and more', { entities: [{ name: 'Globex', type: :product }] }],
    seven_b: [7, 'Seven: results'],
    short_a: ['short', 'Short: a note about nothing']
  }.freeze

  # Without the key, or with nothing in it
  LOOSE = {
    loose: ['Amyloid, said in passing', { metadata: { kind: 'review' } }],
    null: ['Amyloid of an unknown document', { metadata: { document_id: nil } }]
  }.freeze

  KEY = 'document_id'

  STARTS = [
    {}, { tags: ['mesh:diseases'] }, { tags: %w[topic mesh:diseases], tag_match: :all }, { metadata: { kind: 'review' } }, { metadata: { authors: 'Chen' } },
    { metadata: { kind: %w[review letter] } }, { entity: 'Alice Chen' }, { entity: 'Globex' }, { entity_type: :organization },
    { entity: 'Globex', entity_type: :product }, { timeframe: '2024-01-01..2024-12-31' }, { timeframe: '2024-01-05..2025-06-30', tags: ['mesh'] }
  ].freeze

  EVERYTHING = { tags: true, metadata: %w[kind authors year journal document_id], entity_type: true, entities: true, time: :year }.freeze

  def setup
    super
    return unless @ids

    @ids.each_value { @htm.forget(it) }
    @ids = stored(PIECES.transform_values { |document, text, own| [text, piece_options(DOCUMENTS.fetch(document), own || {})] }.merge(LOOSE))
    refuse_models
  end

  # totals

  def test_the_total_is_of_documents
    assert_equal 10, @htm.count
    assert_equal 4, @htm.count(distinct: KEY)
    assert_equal 3, @htm.count('amyloid', distinct: KEY)
    assert_equal 3, @htm.count('amyloid', distinct: :document_id)
    assert_equal 0, @htm.count('zebra', distinct: KEY)
    assert_equal 0, @htm.count(distinct: 'missing')
    assert_equal({ total: 3, total_is: :exact, capped: [] }, @htm.facets('amyloid', distinct: KEY))
  end

  def test_a_document_matches_by_any_one_of_its_pieces
    assert_equal 1, @htm.count('methods', distinct: KEY)
    assert_equal 0, @htm.count('methods deposits', distinct: KEY), 'not by several together'
    assert_equal 2, @htm.count(tags: ['topic'], distinct: KEY)
  end

  def test_any_metadata_key_will_do
    assert_equal 2, @htm.count(distinct: 'journal')
    assert_equal 3, @htm.count(distinct: 'authors'), 'a list is one value'
    assert_equal 0, @htm.count(distinct: "x' ?")
  end

  def test_a_number_and_its_text_are_two_documents
    stored(text: ['Amyloid in the other seven', { metadata: { document_id: '7' } }])
    refuse_models

    assert_equal 4, @htm.count('amyloid', distinct: KEY)
    assert_equal %w[7 7], @htm.facets('amyloid seven', distinct: KEY, ids: true)[:ids].map(&:to_s)
  end

  # facets

  def test_facets_count_documents
    answer = @htm.facets(distinct: KEY, by: { **EVERYTHING, tags: { depth: 1 } })

    assert_equal({ 'mesh' => 3, 'topic' => 2 }, answer[:tags])
    assert_equal({ 'review' => 2, 'letter' => 1, 'note' => 1, 'trial' => 1 }, answer[:metadata]['kind'])
    assert_equal({ 'Chen' => 2, 'Okafor' => 1, 'Silva' => 1 }, answer[:metadata]['authors'])
    assert_equal({ 'plaques' => 1, 'insulin' => 1, 7 => 1, 'short' => 1 }, answer[:metadata][KEY])
    assert_equal({ 'person' => 2, 'organization' => 2, 'product' => 1 }, answer[:entity_type])
    assert_equal({ 'Alice Chen' => 2, 'Globex' => 2 }, answer[:entities])
    assert_equal({ 2022 => 1, 2023 => 1, 2024 => 3, 2025 => 1 }, answer[:time])
  end

  # The promise an interface is built on
  def test_a_count_is_the_total_after_choosing_it_whatever_is_on_already
    [nil, 'amyloid'].product(STARTS).each do |topic, on|
      [[], %i[tags metadata entity_type entities time]].each do |except|
        answer = @htm.facets(topic, by: EVERYTHING, except:, distinct: KEY, **on)
        each_count(answer) do |facet, value, count|
          options = chosen(on, except, facet, value)

          assert_equal count, @htm.count(topic, distinct: KEY, **options), "#{topic} #{facet} #{value.inspect} after #{on} except #{except}"
        end
      end
    end
  end

  def test_a_vector_total_says_when_it_was_capped
    embed_queries
    stub_const(HTM::LongTermMemory::MatchSql, :CAP, 2) do
      answer = @htm.facets('amyloid', strategy: :vector, distinct: KEY, by: { metadata: 'kind' })

      assert_equal [:capped, [:metadata]], answer.values_at(:total_is, :capped)
      assert_operator answer[:total], :<=, 2
    end
    assert_equal [3, :exact], @htm.facets('amyloid', strategy: :vector, distinct: KEY).values_at(:total, :total_is)
  end

  def test_hybrid_counts_documents
    options = { strategy: :hybrid, distinct: KEY }

    assert_equal 2, @htm.count('Globex', sources: %i[fulltext entities], **options)
    embed_queries

    assert_equal 3, @htm.count('Globex and amyloid', sources: %i[fulltext vector entities], **options)
  end

  # ids

  def test_ids_are_the_documents_best_first
    assert_equal documents(@htm.recall('amyloid', distinct: KEY, raw: true, observe: false)), listed('amyloid')
    assert_equal ['insulin', 'plaques', 7, 'short'], listed(nil)
    assert_equal ['insulin', 'plaques', 7], listed(nil, timeframe: '2024-01-01..2024-12-31'), 'insulin by its piece of July'
    assert_empty listed('zebra')
  end

  def test_ids_agree_with_recall_for_every_strategy
    embed_queries
    [{ strategy: :vector }, { strategy: :hybrid, sources: %i[fulltext vector], rerank: false }].each do |options|
      found = documents(@htm.recall('amyloid', distinct: KEY, raw: true, observe: false, **options))
      ids   = listed('amyloid', **options.except(:rerank))

      assert_equal ids, found.first(ids.size), options.inspect
    end
  end

  # recall

  def test_recall_gives_the_best_piece_of_each_document
    assert_equal %i[insulin_a plaques_b seven_a], recalled('amyloid', distinct: KEY, limit: 3).sort
    assert_equal %i[insulin_a plaques_c seven_b short_a], recalled(nil, distinct: KEY)
    assert_equal %i[insulin_b plaques_c], recalled(nil, distinct: KEY, tags: ['topic'])
  end

  def test_the_pages_are_of_documents_and_agree_with_the_total
    [[nil, {}], [nil, { tags: ['mesh'] }], ['amyloid', {}], ['amyloid', { metadata: { kind: 'review' } }]].each do |topic, on|
      total = @htm.count(topic, distinct: KEY, **on)
      found = pages(topic, distinct: KEY, **on)

      assert_equal found.uniq, found
      assert_equal listed(topic, **on), found.first(total)
      assert_equal total, found.size if topic.nil?
    end
  end

  def test_no_document_is_on_two_pages_of_any_strategy
    embed_queries
    [{ strategy: :fulltext }, { strategy: :vector }, { strategy: :hybrid, sources: %i[fulltext vector] },
     { strategy: :hybrid, sources: %i[fulltext vector], rerank: false }].each do |options|
      found = pages('amyloid', distinct: KEY, **options)

      assert_equal found.uniq, found, options.inspect
      assert_equal found, documents(@htm.recall('amyloid', distinct: KEY, limit: 10, raw: true, observe: false, **options)), options.inspect
    end
  end

  def test_a_page_is_filled_past_a_document_of_many_pieces
    few  = { few: ['One quartz in a longer sentence about stones', { occurred_at: '2025-12-01', metadata: { document_id: 'few' } }] }
    many = Array.new(30) { |i| [:"many_#{i}", ["Quartz quartz quartz #{i}", { occurred_at: '2026-01-01', metadata: { document_id: 'many' } }]] }.to_h
    stored(few.merge(many))

    [[nil, {}], ['quartz', {}], ['quartz', { strategy: :vector }], ['quartz', { strategy: :hybrid, sources: %i[fulltext vector] }]].each do |topic, options|
      assert_equal %w[many few], documents(@htm.recall(topic, distinct: KEY, limit: 2, raw: true, **options)), [topic, options].inspect
    end
  end

  def test_a_fuzzy_match_does_not_repeat_a_document
    found = @htm.recall('amyloid', distinct: KEY, limit: 20, raw: true, observe: false)

    assert_equal(3, found.count { it['match_type'] == 'tsvector' })
    assert_equal documents(found).uniq, documents(found)
  end

  def test_with_relevance_scores_one_piece_of_each_document
    found = @htm.recall('amyloid', distinct: KEY, with_relevance: true, raw: true, observe: false)

    assert_equal documents(found).uniq, documents(found)
    assert_empty %w[insulin plaques] - documents(found)
  end

  def test_rows_look_as_they_do_without_distinct
    embed_queries
    [[nil, {}], ['amyloid', {}], ['amyloid', { strategy: :vector }], ['amyloid', { strategy: :hybrid, sources: %i[fulltext vector] }]].each do |topic, options|
      options = { raw: true, observe: false, limit: 1, metadata: { document_id: 'plaques' }, **options }

      assert_equal @htm.recall(topic, **options).first.keys, @htm.recall(topic, distinct: KEY, **options).first.keys, options.inspect
    end
  end

  def test_memories_of_no_document_are_left_out
    assert_equal 6, @htm.count('amyloid')
    refute_includes recalled('amyloid', distinct: KEY), :loose
    refute_includes recalled(nil, distinct: KEY), :null
    assert_equal 1, @htm.recall(nil, distinct: KEY, limit: 1).size, 'distinct is a filter, so no other is needed'
  end

  def test_a_proposition_is_no_document
    HTM.with_namespace(@namespace) do
      HTM::Models::Node.create_proposition('Amyloid is a protein.', source: HTM::Models::Node[@ids[:plaques_b]], robot_id: @htm.robot_id)
    end

    assert_equal 7, @htm.count('amyloid')
    assert_equal 3, @htm.count('amyloid', distinct: KEY)
    refute_includes recalled('amyloid', distinct: KEY, limit: 20), nil
  end

  # no model, no writing, no mixed up answers

  def test_words_and_filters_ask_no_model
    @htm.recall('amyloid', distinct: KEY, observe: false)
    @htm.recall(nil, distinct: KEY, tags: ['mesh'], observe: false)

    assert_equal 3, @htm.facets('amyloid', distinct: KEY, by: EVERYTHING, ids: true)[:total]
  end

  def test_the_cache_tells_distinct_apart
    [[nil, 6], [KEY, 3], ['journal', 2]].each { |distinct, total| assert_equal total, @htm.count('amyloid', distinct:), distinct.inspect }
    [[nil, 10], [KEY, 4], ['journal', 2]].each do |distinct, total|
      assert_equal total, @htm.recall(nil, timeframe: '2000-01-01..2100-01-01', distinct:, observe: false).size
    end
  end

  def test_a_bad_key_is_refused
    ['', ' ', 5, true, ['document_id'], { document_id: 1 }].each do |distinct|
      assert_raises(HTM::ValidationError, distinct.inspect) { @htm.recall('amyloid', distinct:) }
      assert_raises(HTM::ValidationError, distinct.inspect) { @htm.count('amyloid', distinct:) }
    end
  end

  # the parts

  def test_a_document_key_writes_the_sql_of_its_value
    key = HTM::DocumentKey.build(:document_id)

    assert_nil HTM::DocumentKey.build(nil)
    assert_equal "(n.metadata -> 'document_id')", key.value_sql('n')
    assert_equal "(metadata -> 'document_id')::text COLLATE \"C\"", key.text_sql
    assert_equal "(metadata -> 'it''s') <> 'null'::jsonb", HTM::DocumentKey.build("it's").held_sql
  end

  def test_a_window_grows_until_the_page_is_full
    HTM.with_namespace(@namespace) do
      asked = []
      page  = ranked_page(limit: 3, offset: 1)
      rows  = with_spread(1) { page.rows { |count, skipped| ranked_nodes(count, skipped).tap { asked << [count, skipped] } } }

      assert_equal [[4, 0], [16, 0]], asked
      assert_equal @ids.values_at(:seven_b, :insulin_b, :plaques_c), ids_of(rows)
      assert_equal %w[id occurred_at], rows.first.keys
    end
  end

  def test_a_page_past_the_end_is_empty
    HTM.with_namespace(@namespace) { assert_empty(ranked_page(limit: 2, offset: 4).rows { |count, skipped| ranked_nodes(count, skipped) }) }
  end

  def test_without_distinct_a_page_is_what_the_search_gives
    page = HTM::LongTermMemory::RankedPage.new(filters: HTM::SearchFilters.none, order: %w[id], limit: 2, offset: 1)

    HTM.with_namespace(@namespace) do
      assert_equal @ids.values_at(:seven_b, :seven_a), ids_of(page.rows { |count, skipped| ranked_nodes(count, skipped) })
    end
  end

  private

  def ids_of(rows) = rows.map { it['id'] }

  # Newest stored first
  def ranked_page(**)
    HTM::LongTermMemory::RankedPage.new(filters: HTM::SearchFilters.build(distinct: KEY), order: %w[id], **)
  end

  def ranked_nodes(count, skipped)
    HTM::Models::Node.where(id: @ids.values_at(*PIECES.keys)).naked.select(:id, :occurred_at).order(Sequel.desc(:id)).limit(count, skipped)
  end

  def with_spread(spread, &) = stub_const(HTM::LongTermMemory::RankedPage, :SPREAD, spread, &)

  # The options of a document with those of one piece on top
  def piece_options(document, own)
    document.merge(own) do |_name, shared, extra|
      case shared
      when Array then shared + extra
      when Hash then shared.merge(extra)
      else extra
      end
    end
  end

  # The document of each row
  def documents(rows)
    held = HTM.with_namespace(@namespace) { HTM::Models::Node.where(id: rows.map { it['id'] }).to_hash(:id, :metadata) }
    rows.map { held.fetch(it['id'])[KEY] }
  end

  def listed(topic, **) = @htm.facets(topic, distinct: KEY, ids: true, **)[:ids]

  # Documents on every page of one, up to an empty one
  def pages(topic, **)
    (0..).lazy.map { documents(@htm.recall(topic, limit: 1, offset: it, raw: true, observe: false, **)) }.take_while(&:any?).to_a.flatten
  end

  def each_count(answer)
    answer.slice(:tags, :entity_type, :entities, :time).each { |facet, counts| counts.each { |value, count| yield facet, value, count } }
    answer[:metadata].each { |key, counts| counts.each { |value, count| yield key, value, count } }
  end

  # What a search asks for once a value is chosen beside the filters +on+; a
  # facet in +except+ was counted without its own
  def chosen(on, except, facet, value)
    case facet
    when :tags
      kept = except.include?(:tags) ? [] : on.fetch(:tags, [])
      on.merge(tags: [*kept, value], tag_match: :all)
    when :entity_type then on.merge(entity_type: value)
    when :entities
      kept = except.include?(:entities) ? on.except(:entity) : on
      kept.merge(entities: [value], entity_match: :all)
    when :time then on.merge(timeframe: year_within(except.include?(:time) ? nil : on[:timeframe], value))
    else chosen_metadata(on, except, facet, value)
    end
  end

  # Beside a value of the same key that is asked for already, another one can
  # only be in the same stored list: [[a, b]] asks for a list holding both
  def chosen_metadata(on, except, key, value)
    asked = except.include?(:metadata) ? {} : on.fetch(:metadata, {}).slice(key.to_sym)
    return on.merge(metadata: { **on.fetch(:metadata, {}), key.to_sym => value }) if asked.empty? || Array(asked.values.first).include?(value)

    on.merge(metadata: { **on[:metadata], key.to_sym => [[*asked.values.first, value]] })
  end

  def year_within(timeframe, year)
    first, last = timeframe.to_s.split('..')
    "#{[first, "#{year}-01-01"].compact.max}..#{[last, "#{year}-12-31"].compact.min}"
  end

  def stub_const(owner, name, value)
    before = owner.const_get(name)
    owner.send(:remove_const, name)
    owner.const_set(name, value)
    yield
  ensure
    owner.send(:remove_const, name)
    owner.const_set(name, before)
  end
end
