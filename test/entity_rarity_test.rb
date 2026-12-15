# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# Rarity weighting of hybrid search's entity source (entity.rarity_weighting):
# the SQL HTM::LongTermMemory::EntityRarity builds, and the ranks it gives
# end to end. No LLM: mentions are linked by hand and the query has no embedding.
class EntityRarityTest < Minitest::Test
  include EntityTestSupport

  EntityRarity = HTM::LongTermMemory::EntityRarity

  # An embedding service with no embedding to give
  module NoEmbedding
    def self.embed(_text) = []
  end

  def setup
    super
    @htm    = HTM.new(robot_name: "entity-rarity-#{@marker}")
    @common = entity('Acme', type: 'organization')
    @rare   = entity('Dana Whitfield')
    @acme_notes = 4.times.map { about("Acme note #{it}", @common) }
    @dana_note  = about('Dana Whitfield decided', @rare)
    @both       = about('Dana Whitfield decided for Acme', @rare, @common)
  end

  def teardown
    HTM::Models::Robot.where(name: "entity-rarity-#{@marker}").delete if database_available? && @marker
    super
  end

  # the SQL

  def test_weight_sql_is_a_smoothed_inverse_document_frequency
    assert_equal 'ln(1 + 10::numeric / m.mention_count)', EntityRarity.weight_sql(10, 'm.mention_count')
    assert_in_delta Math.log(1 + (10 / 4.0)), weight_of(10, 4), 1e-12
    assert_operator weight_of(1000, 3), :>, weight_of(1000, 400)
  end

  def test_an_entity_every_node_mentions_still_has_a_weight
    assert_in_delta Math.log(2), weight_of(50, 50), 1e-12
  end

  def test_named_cte_holds_the_family_rows
    assert_equal "entity_named AS (\n  SELECT * FROM (VALUES (7, 7), (9, 7)) AS named(member_id, entity_id)\n)",
                 EntityRarity.named_cte('(7, 7), (9, 7)')
  end

  def test_weights_cte_counts_mentions_as_the_entity_model_does
    sql = EntityRarity.weights_cte

    assert_includes sql, format(HTM::Models::Entity::MENTIONS_SQL, members: 'entity_named AS r(id, root_id)', columns: '')
    assert_equal EntityRarity.mention_counts_sql,
                 format(HTM::Models::Entity::MENTIONS_SQL, members: 'entity_named AS r(id, root_id)', columns: '')
    assert_includes sql, 'ln(1 + corpus.total::numeric / m.mention_count) as weight'
    assert_includes sql, '(SELECT count(*) as total FROM nodes WHERE deleted_at IS NULL) corpus'
  end

  def test_the_entity_listing_counts_mentions_with_the_same_sql
    assert_includes HTM::Models::Entity::STATS_SQL, format(HTM::Models::Entity::MENTIONS_SQL, members: 'roots r',
                                                                                             columns: ', MIN(n.occurred_at) AS first_seen_at, MAX(n.occurred_at) AS last_seen_at')
  end

  def test_candidates_cte_orders_and_limits_by_weight
    sql = EntityRarity.candidates_cte(additional_sql_n: 'AND n.x = 1', candidate_limit: '30; DROP')

    assert_includes sql, 'SELECT n.id, count(*) as entity_matches, sum(m.weight) as entity_weight'
    assert_includes sql, 'SELECT DISTINCT ne.node_id, w.entity_id, w.weight'
    assert_includes sql, "WHERE n.deleted_at IS NULL\n  AND n.x = 1"
    assert_includes sql, "ORDER BY entity_weight DESC, n.id DESC\n  LIMIT 30\n"
  end

  def test_ctes_are_one_entry_of_a_with_list
    parts = { additional_sql_n: '', candidate_limit: 5 }

    assert_equal [EntityRarity.named_cte('(1, 1)'), EntityRarity.weights_cte, EntityRarity.candidates_cte(**parts)].join(",\n"),
                 EntityRarity.ctes(entity_values: '(1, 1)', **parts)
  end

  # the weights the database computes

  def test_weights_follow_the_mention_counts_htm_entities_reports
    total = HTM::Models::Node.count

    assert_equal([5, 2], [@common, @rare].map { HTM::Models::Entity[it.id].mention_count })
    assert_in_delta Math.log(1 + (total / 5.0)), weights[@common.id], 1e-9
    assert_in_delta Math.log(1 + (total / 2.0)), weights[@rare.id], 1e-9
  end

  def test_soft_deleted_nodes_are_neither_mentions_nor_part_of_the_corpus
    before = weights
    3.times { @htm.forget(about("Forgotten Acme note #{it}", @common)) }

    assert_equal before, weights
  end

  def test_a_merged_entity_counts_for_its_family
    duplicate = entity('D. Whitfield')
    2.times { about("D. Whitfield note #{it}", duplicate) }
    duplicate.merge_into!(@rare)
    total = HTM::Models::Node.count

    assert_equal [@common.id, @rare.id].sort, weights.keys.sort
    assert_in_delta Math.log(1 + (total / 4.0)), weights[@rare.id], 1e-9
  end

  def test_an_entity_no_active_node_mentions_has_no_weight
    unmentioned = entity('Nobody Mentioned')

    assert_empty weights(unmentioned)
  end

  # end to end

  def test_a_node_mentioning_a_rare_entity_outranks_nodes_mentioning_only_a_common_one
    rows = hybrid("#{@rare.name} #{@common.name}")

    assert_equal([1, 2], rows.values_at(@both, @dana_note).map { it['entity_rank'] })
    assert_equal [3], rows.values_at(*@acme_notes).map { it['entity_rank'] }.uniq
    assert_equal([2, 1, 1], rows.values_at(@both, @dana_note, @acme_notes.first).map { it['entity_matches'] })
    assert_operator rows[@dana_note]['rrf_score'], :>, rows.values_at(*@acme_notes).map { it['rrf_score'] }.max
  end

  def test_with_the_flag_off_nodes_are_ranked_by_how_many_entities_they_mention
    HTM.configure { it.entity.rarity_weighting = false }
    rows = hybrid("#{@rare.name} #{@common.name}")

    assert_equal([1, 2], rows.values_at(@both, @dana_note).map { it['entity_rank'] })
    assert_equal [2], rows.values_at(*@acme_notes).map { it['entity_rank'] }.uniq
    assert_equal([2, 1, 1], rows.values_at(@both, @dana_note, @acme_notes.first).map { it['entity_matches'] })
  end

  def test_switching_the_flag_is_not_answered_from_the_cache
    query = "#{@rare.name} #{@common.name}"
    weighted = hybrid(query)[@acme_notes.first]['entity_rank']
    HTM.configure { it.entity.rarity_weighting = false }

    assert_equal [3, 2], [weighted, hybrid(query)[@acme_notes.first]['entity_rank']]
  end

  def test_the_candidate_limit_keeps_the_rare_entitys_nodes
    query = "#{@rare.name} #{@common.name}"
    newer = 3.times.map { about("Later Acme note #{it}", @common) }

    assert_equal [@both, @dana_note].sort, entity_ids(hybrid(query, candidate_limit: 1)).first(2)

    HTM.configure { it.entity.rarity_weighting = false }

    assert_equal [@both, *newer.last(2)].sort, entity_ids(hybrid(query, candidate_limit: 1))
  end

  def test_nodes_mentioning_entities_of_equal_rarity_share_a_rank
    other = entity('Lee Okafor')
    theirs = [about('Lee Okafor agreed', other), about('Lee Okafor objected', other)]
    rows = hybrid("#{@rare.name} #{other.name}")

    assert_equal [1], rows.values_at(@dana_note, @both, *theirs).map { it['entity_rank'] }.uniq
  end

  def test_a_node_writing_one_entity_two_ways_counts_it_once
    HTM::Models::NodeEntity.link(node_id: @dana_note, entity_id: @rare.id, surface_text: 'Dana')
    duplicate = entity('D. Whitfield')
    HTM::Models::NodeEntity.link(node_id: @dana_note, entity_id: duplicate.id, surface_text: duplicate.name)
    duplicate.merge_into!(@rare)
    rows = hybrid("#{@rare.name} #{@common.name}")

    assert_equal [1, 2], rows[@dana_note].values_at('entity_matches', 'entity_rank')
    assert_equal [2, 1], rows[@both].values_at('entity_matches', 'entity_rank')
  end

  def test_the_weights_ignore_the_recall_filters_but_the_candidates_do_not
    old = about('Dana Whitfield long ago', @rare, occurred_at: '2020-01-01')
    rows = hybrid("#{@rare.name} #{@common.name}", timeframe: Time.utc(2019, 1, 1)..Time.utc(2021, 1, 1))

    assert_equal [old], entity_ids(rows)
  end

  private

  # Remembers +text+ and links +entities+ to it
  #
  # @return [Integer] the node id
  def about(text, *entities, **)
    id = @htm.remember("#{text} #{@marker}", **)
    entities.each { HTM::Models::NodeEntity.link(node_id: id, entity_id: it.id, surface_text: it.name) }
    id
  end

  # @return [Float] what the database computes for weight_sql
  def weight_of(total, mentions) = HTM.db.fetch("SELECT #{EntityRarity.weight_sql(total, mentions)} AS weight").get(:weight).to_f

  # @return [Hash{Integer => Float}] the entity_weights rows for the named entities
  def weights(*entities)
    entities = [@common, @rare] if entities.empty?
    values = HTM::LongTermMemory::HybridSearch::EntitySignal.values(entities)
    sql = "WITH #{EntityRarity.named_cte(values)},\n#{EntityRarity.weights_cte}\nSELECT entity_id, weight FROM entity_weights"
    HTM.db.fetch(sql).to_h { [it[:entity_id], it[:weight].to_f] }
  end

  # Hybrid rows by node id, from the fulltext and entity searches only:
  # without a query embedding there is no vector search
  def hybrid(query, candidate_limit: 100, **filters)
    @htm.long_term_memory.search_hybrid(query:, limit: 100, candidate_limit:, embedding_service: NoEmbedding,
                                        filters: HTM::SearchFilters.build(**filters))
        .to_h { [it['id'], it] }
  end

  # @return [Array<Integer>] sorted ids of the rows the entity search found
  def entity_ids(rows) = rows.values.select { it['sources'].include?('entities') }.map { it['id'] }.sort
end
