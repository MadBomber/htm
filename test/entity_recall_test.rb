# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# Recall filtered and ranked by entity: HTM#recall's entity:, entities:,
# entity_match: and entity_type: with every strategy, and hybrid search's
# entity signal
class EntityRecallTest < Minitest::Test
  include ExactNeighbors
  include EntityTestSupport

  STRATEGIES = %i[fulltext vector hybrid].freeze

  # An embedding service with no embedding to give
  module NoEmbedding
    def self.embed(_text) = []
  end

  def setup
    super
    @htm = HTM.new(robot_name: "entity-recall-#{@marker}")
    @alice  = entity('Alice Chen')
    @globex = entity('Globex', type: 'organization')
    @hers   = about('Alice Chen booked travel to Berlin', @alice, occurred_at: '2025-01-10', valid_until: '2025-03-01')
    @theirs = about('Globex signed the travel contract', @globex, occurred_at: '2025-06-10')
    @shared = about('Alice Chen met Globex about travel', @alice, @globex, occurred_at: '2025-06-12', metadata: { team: 'sales' })
    @nobody = about('Nobody in particular discussed travel', occurred_at: '2025-06-14')
  end

  def teardown
    HTM::Models::Robot.where(name: "entity-recall-#{@marker}").delete if database_available? && @marker
    super
  end

  def test_entity_keeps_the_nodes_mentioning_it
    each_strategy do |strategy|
      assert_equal [@hers, @shared].sort, found(strategy, entity: @alice.name), strategy
    end
  end

  def test_entity_may_be_an_id_or_a_record
    each_strategy do |strategy|
      assert_equal [@theirs, @shared].sort, found(strategy, entity: @globex.id), strategy
      assert_equal [@theirs, @shared].sort, found(strategy, entity: @globex), strategy
    end
  end

  def test_entities_match_any_by_default_and_all_on_request
    names = [@alice.name, @globex.name]

    each_strategy do |strategy|
      assert_equal [@hers, @theirs, @shared].sort, found(strategy, entities: names), strategy
      assert_equal [@shared], found(strategy, entities: names, entity_match: :all), strategy
    end
  end

  # The type is this test's own: the vector strategy ranks every node in the
  # database, so a shared type such as organization would let in other rows
  def test_entity_type_keeps_nodes_mentioning_any_entity_of_the_type
    type = "guild_#{@marker.downcase}"
    weavers = entity('Weavers', type:)
    dyers = entity('Dyers', type:)
    woven = about('The Weavers planned travel', weavers)
    mixed = about('Alice Chen met the Dyers about travel', @alice, dyers)

    each_strategy do |strategy|
      assert_equal [woven, mixed].sort, found(strategy, entity_type: type), strategy
      assert_equal [woven, mixed].sort, found(strategy, entity_type: [type, "nobody_#{@marker.downcase}"]), strategy
      assert_equal [@shared], found(strategy, entity: @alice.name, entity_type: %i[person organization], entities: [@globex.name],
                                              entity_match: :all), strategy
    end
  end

  def test_an_unknown_entity_finds_nothing
    each_strategy do |strategy|
      assert_empty found(strategy, entity: named('Nobody Known')), strategy
      assert_empty found(strategy, entities: [@alice.name, named('Nobody Known')], entity_match: :all), strategy
    end
  end

  def test_aliases_and_merged_entities_resolve_to_the_same_nodes
    @alice.add_alias(named('Dr. Chen'))
    duplicate = entity('A. Chen')
    extra = about('A. Chen cancelled the travel booking', duplicate)
    duplicate.merge_into!(@alice)
    @htm.long_term_memory.clear_cache!

    each_strategy do |strategy|
      [@alice.name, named('Dr. Chen'), duplicate.name].each do |name|
        assert_equal [@hers, @shared, extra].sort, found(strategy, entity: name), "#{strategy} #{name}"
      end
    end
  end

  def test_entity_combines_with_timeframe_as_of_and_metadata
    january = Time.utc(2025, 1, 1)..Time.utc(2025, 1, 31)

    each_strategy do |strategy|
      assert_equal [@hers], found(strategy, entity: @alice.name, timeframe: january), strategy
      assert_equal [@shared], found(strategy, entity: @alice.name, as_of: '2025-07-01'), strategy
      assert_equal [@shared], found(strategy, entity: @alice.name, metadata: { team: 'sales' }), strategy
      assert_empty found(strategy, entity: @globex.name, timeframe: january), strategy
    end
  end

  def test_entity_combines_with_status_and_min_confidence
    guess = about('Alice Chen may travel to Lisbon', @alice, status: :hypothesis, confidence: 0.3)

    each_strategy do |strategy|
      assert_equal [guess], found(strategy, entity: @alice.name, status: :hypothesis), strategy
      assert_equal [@hers, @shared].sort, found(strategy, entity: @alice.name, min_confidence: 0.5), strategy
    end
  end

  def test_forgotten_nodes_leave_and_restored_nodes_return
    each_strategy do |strategy|
      @htm.forget(@hers)
      assert_equal [@shared], found(strategy, entity: @alice.name), strategy
      @htm.restore(@hers)
      assert_equal [@hers, @shared].sort, found(strategy, entity: @alice.name), strategy
    end
  end

  def test_entity_writes_invalidate_cached_recalls
    each_strategy do |strategy|
      late = about("Somebody else planned travel #{strategy}")
      before = found(strategy, entity: @alice.name)
      @htm.add_entity(late, @alice.name, type: :person)

      assert_equal (before + [late]).sort, found(strategy, entity: @alice.name), strategy
    end
  end

  def test_relevance_recall_takes_the_entity_filter
    ids = @htm.recall("travel #{@marker}", with_relevance: true, raw: true, limit: 50, entity: @alice.name).map { it['id'] }

    assert_equal [@hers, @shared].sort, ids.sort
  end

  def test_recall_rejects_bad_entity_options
    assert_raises(HTM::ValidationError) { @htm.recall('travel', entity_match: :most) }
    assert_raises(HTM::ValidationError) { @htm.recall('travel', entity_type: 'no;type') }
  end

  def test_hybrid_boosts_nodes_mentioning_the_entities_the_query_names
    rows = hybrid("travel #{@alice.name}")
    mine = rows.select { [@hers, @theirs, @shared, @nobody].include?(it['id']) }.to_h { [it['id'], it] }

    assert_equal [@hers, @shared].sort, rows.select { it['sources'].include?('entities') }.map { it['id'] }.sort
    assert_equal([1, 1], mine.values_at(@hers, @shared).map { it['entity_rank'] })
    assert_equal([1, 1, 0, 0], mine.values_at(@hers, @shared, @theirs, @nobody).map { it['entity_matches'] })
    assert_nil mine[@nobody]['entity_rank']
    assert_operator mine.values_at(@hers, @shared).map { it['rrf_score'] }.min, :>,
                    mine.values_at(@theirs, @nobody).map { it['rrf_score'] }.max
  end

  def test_hybrid_ranks_nodes_by_how_many_named_entities_they_mention
    rows = hybrid("#{@alice.name} #{@globex.name}").to_h { [it['id'], it] }

    assert_equal([2, 1, 1], rows.values_at(@shared, @hers, @theirs).map { it['entity_matches'] })
    assert_equal([1, 2, 2], rows.values_at(@shared, @hers, @theirs).map { it['entity_rank'] })
    assert_equal @shared, rows.keys.first
  end

  def test_hybrid_orders_equal_scores_newest_first
    @alice.add_alias("Wvwv Xyxy") # shares no trigram with the notes, so only the entity search finds them
    extra = 3.times.map { about("Unrelated note number #{it}", @alice) }
    rows  = hybrid("wvwv xyxy").select { extra.include?(it['id']) }

    assert_equal 1, rows.map { it['rrf_score'] }.uniq.size
    assert_equal(extra.sort.reverse, rows.map { it['id'] })
  end

  def test_hybrid_counts_a_merged_name_for_its_entity
    duplicate = entity('A. Chen')
    extra = about('A. Chen cancelled a booking', duplicate)
    duplicate.merge_into!(@alice)
    @htm.long_term_memory.clear_cache!

    rows = hybrid("travel #{duplicate.name} #{@alice.name}").to_h { [it['id'], it] }

    assert_equal([1, 1], rows.values_at(extra, @hers).map { it['entity_matches'] })
  end

  def test_hybrid_has_no_entity_search_when_the_query_names_none
    rows = hybrid("travel #{@marker}")

    refute_empty rows
    assert(rows.all? { it['entity_rank'].nil? && it['entity_matches'].zero? && !it['sources'].include?('entities') })
    assert_nil HTM::LongTermMemory::HybridSearch::EntitySignal.values([])
  end

  def test_the_entity_signal_respects_the_filters
    rows = hybrid("travel #{@alice.name}", timeframe: Time.utc(2025, 6, 1)..Time.utc(2025, 6, 30))

    assert_equal([@shared], rows.select { it['sources'].include?('entities') }.map { it['id'] })
    refute_includes rows.map { it['id'] }, @hers
  end

  private

  def each_strategy(&) = STRATEGIES.each(&)

  # Remembers +text+ and links +entities+ to it
  #
  # @return [Integer] the node id
  def about(text, *entities, **)
    id = @htm.remember("#{text} #{@marker}", **)
    entities.each { HTM::Models::NodeEntity.link(node_id: id, entity_id: it.id, surface_text: it.name) }
    id
  end

  # Sorted ids of the nodes a recall of "travel" finds
  def found(strategy, **filters)
    @htm.recall("travel #{@marker}", strategy:, raw: true, limit: 50, **filters).map { it['id'] }.sort
  end

  # Hybrid rows for +query+ from the fulltext, tag and entity searches
  # only: without a query embedding there is no vector search, whose ranks
  # depend on every other node in the database
  def hybrid(query, **filters)
    @htm.long_term_memory.search_hybrid(query:, limit: 100, embedding_service: NoEmbedding,
                                        filters: HTM::SearchFilters.build(**filters))
  end
end
