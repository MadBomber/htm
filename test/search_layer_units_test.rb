# frozen_string_literal: true

require_relative 'test_helper'

# The search layer's helpers that run no query (a few need the models loaded): sparsevec
# conversion, relevance scoring, tag matching SQL, and hybrid search's
# RRF query, rows, tag depth scoring and merging.
class SearchLayerUnitsTest < Minitest::Test
  Sparsevec = HTM::SqlBuilder::Sparsevec
  Jaccard = HTM::LongTermMemory::RelevanceScorer::HierarchicalJaccard
  TagMatchSql = HTM::LongTermMemory::TagOperations::TagMatchSql
  RrfSql = HTM::LongTermMemory::HybridSearch::RrfSql
  RrfRows = HTM::LongTermMemory::HybridSearch::RrfRows
  TagDepth = HTM::LongTermMemory::HybridSearch::TagDepth

  # RelevanceScorer alone, with fixed weights and no database
  class Scorer
    include HTM::LongTermMemory::RelevanceScorer

    public :semantic_score, :tag_score, :recency_score, :access_score, :normalize_signal, :rescale_signal

    def recency_half_life_hours = 1.0
  end

  # SqlBuilder::Sparsevec

  def test_sparsevec_entries_drop_zeros_and_count_from_one
    assert_equal ['2:0.5', '4:-1.0'], Sparsevec.entries([0, 0.5, 0.0, -1])
  end

  def test_sparsevec_pairs_count_from_zero
    assert_equal [[0, 0.5], [3, -0.25]], Sparsevec.pairs('{1:0.5,4:-0.25}/2000')
    assert_equal [], Sparsevec.pairs('{}/2000')
    assert_raises(ArgumentError) { Sparsevec.pairs('[1,2]') }
  end

  def test_dense_length_reaches_the_highest_index
    assert_equal 4, Sparsevec.dense_length([[0, 0.5], [3, 1.0]])
    assert_equal 0, Sparsevec.dense_length([])
  end

  def test_densify_pads_and_truncates
    assert_equal [0.5, 0.0, 0.0, 1.0], Sparsevec.densify([[0, 0.5], [3, 1.0]])
    assert_equal [0.5, 0.0], Sparsevec.densify([[0, 0.5], [3, 1.0]], 2)
    assert_equal [0.5, 0.0, 0.0, 1.0, 0.0], Sparsevec.densify([[0, 0.5], [3, 1.0]], 5)
  end

  # RelevanceScorer helpers

  def test_semantic_score_falls_back_to_neutral
    scorer = Scorer.new

    assert_in_delta 0.8, scorer.semantic_score({ 'similarity' => '0.8' })
    assert_in_delta 0.5, scorer.semantic_score({})
  end

  def test_tag_score_is_neutral_without_tags_on_either_side
    scorer = Scorer.new

    assert_in_delta 0.5, scorer.tag_score([], ['a'])
    assert_in_delta 0.5, scorer.tag_score(['a'], [])
    assert_in_delta 1.0, scorer.tag_score(['a'], ['a'])
  end

  def test_recency_score_halves_every_half_life
    scorer = Scorer.new

    assert_in_delta Math.exp(-2.0), scorer.recency_score(Time.now - 7200), 0.001
  end

  def test_a_future_memory_is_no_more_recent_than_one_from_this_moment
    now = Time.now

    assert_in_delta 1.0, Scorer.new.recency_score(now + (30 * 86_400))
    assert_in_delta 1.0, Scorer.new.recency_score(now + (30 * 86_400), now)
    assert_in_delta 1.0, Scorer.new.recency_score(now, now)
  end

  def test_access_score_is_log_normalized
    scorer = Scorer.new

    assert_in_delta 0.0, scorer.access_score(nil)
    assert_in_delta Math.log(10) / 10.0, scorer.access_score(9)
  end

  def test_rescale_signal_leaves_missing_signals_alone
    scorer = Scorer.new
    candidate = { 'similarity' => nil }

    scorer.rescale_signal(candidate, 'similarity', 0.0, 1.0)
    scorer.rescale_signal(candidate, 'text_rank', 0.0, 1.0)

    assert_equal({ 'similarity' => nil }, candidate)
  end

  def test_normalize_signal_maps_to_zero_one
    candidates = [{ 'text_rank' => 2.0 }, { 'text_rank' => 4.0 }, {}]

    Scorer.new.normalize_signal(candidates, 'text_rank')

    assert_equal [{ 'text_rank' => 0.0 }, { 'text_rank' => 1.0 }, {}], candidates
  end

  # RelevanceScorer::HierarchicalJaccard

  def test_jaccard_edge_cases
    assert_in_delta 0.0, Jaccard.similarity([], ['a'])
    assert_in_delta 1.0, Jaccard.similarity(%w[a b], %w[b a])
  end

  def test_jaccard_partial_hierarchy_match
    # a:b:c vs a:b shares 2 of 3 levels, weight 1/3
    assert_in_delta 2.0 / 3, Jaccard.similarity(['a:b:c'], ['a:b'])
  end

  def test_jaccard_terms_add_weight_for_other_roots
    terms = Jaccard.terms(['a'], %w[a b])

    assert_equal [[1.0, 1.0], [0.0, 0.5]], terms
    assert_equal [1.0, 1.5], Jaccard.sum_terms(terms)
  end

  def test_level_similarity
    assert_equal [2.0 / 3, 1.0 / 3], Jaccard.level_similarity(%w[a b c], %w[a b])
    assert_equal [0.0, 0.5], Jaccard.level_similarity(%w[x y], %w[a])
  end

  # RelevanceScorer::TagSearch

  def test_tag_search_match_modes
    skip_without_database
    tag_search = HTM::LongTermMemory::RelevanceScorer::TagSearch

    refute_includes tag_search.query(%w[a b], :any, HTM::SearchFilters.none).sql, 'HAVING'
    assert_match(/HAVING \(count\(DISTINCT "wanted"\."name"\) = 2\)/, tag_search.query(%w[a b b], :all, HTM::SearchFilters.none).sql)
    assert_includes tag_search.query(%w[a], :any, HTM::SearchFilters.none).sql, "starts_with(tags.name, wanted.name || ':')"
    assert_includes tag_search.query(%w[a], :any, HTM::SearchFilters.build(timeframe: Time.at(0)..Time.at(1))).sql,
                    'nodes.occurred_at <='
    assert_raises(KeyError) { tag_search.query(%w[a], :some, HTM::SearchFilters.none) }
  end

  # TagOperations::ExpiringValue

  def test_expiring_value_recomputes_after_ttl
    value = HTM::LongTermMemory::TagOperations::ExpiringValue.new(10)
    start = Time.at(1000)
    calls = 0

    assert_equal 1, value.fetch(start) { calls += 1 }
    assert_equal 1, value.fetch(start + 10) { calls += 1 }
    assert_equal 2, value.fetch(start + 11) { calls += 1 }
    value.clear
    assert_equal 3, value.fetch(start + 11) { calls += 1 }
  end

  # TagOperations::TagMatchSql

  def test_parent_paths
    assert_equal ['a', 'a:b'], TagMatchSql.parent_paths(%w[a b c])
    assert_equal [], TagMatchSql.parent_paths(%w[a])
  end

  def test_name_in_and_empty_parts
    sql, params = TagMatchSql.name_in(%w[x y], 2)

    assert_equal "(SELECT name, 2 as priority FROM tags WHERE IN_NAMESPACE(tags) AND name IN (?, ?))", sql
    assert_equal %w[x y], params
    assert_nil TagMatchSql.name_in([], 1)
    assert_nil TagMatchSql.component([])
    assert_nil TagMatchSql.trigram([], 0.3)
    assert_nil TagMatchSql.union([], 10)
  end

  def test_component_params_escape_like_wildcards
    assert_equal ['a_b', 'a\\_b:%', '%:a\\_b', '%:a\\_b:%'], TagMatchSql.component_params('a_b')
  end

  def test_trigram_clamps_similarity
    _sql, params = TagMatchSql.trigram(%w[a b], 2)

    assert_equal ['a', 1.0, 'b', 1.0], params
  end

  def test_union_appends_the_limit
    sql, params = TagMatchSql.union([['(A)', [1]], ['(B)', [2, 3]]], 50)

    assert_equal "SELECT DISTINCT name FROM ((A) UNION (B)) AS matches ORDER BY name LIMIT ?", sql
    assert_equal [1, 2, 3, 50], params
  end

  # HybridSearch::RrfSql

  def rrf_query(embedding_literal: nil, tag_literals: nil, entity_values: nil, **)
    RrfSql::Query.new(query_literal: "'q'", embedding_literal:, tag_literals:,
                      entity_values:, additional_sql: '', additional_sql_n: 'AND n.x = 1', candidate_limit: 30, limit: 10, **)
  end

  def test_equal_distances_are_cut_by_id_not_by_row_order
    assert_match(%r{ORDER BY embedding <=> '\{1:1\}/3'::sparsevec, id DESC\s+LIMIT 30}, rrf_query(embedding_literal: "'{1:1}/3'").to_sql)
  end

  # search.disabled_sources

  def every_source_query(**) = rrf_query(embedding_literal: "'{1:1}/3'", tag_literals: "'a'", entity_values: '(7, 7)', **)

  def test_no_source_is_disabled_unless_asked
    query = every_source_query

    assert_empty query.disabled_sources
    assert_equal %w[fr tr vr er], query.sources.map(&:name)
  end

  def test_each_source_can_be_disabled_alone
    skip_without_database # the tag search's SQL comes from the Tag model, which loads on connecting

    { fulltext: %w[tr vr er], tags: %w[fr vr er], vector: %w[fr tr er], entities: %w[fr tr vr] }.each do |name, left|
      query = every_source_query(disabled_sources: [name])

      assert_equal left, query.sources.map(&:name), name
      refute_includes query.to_sql, RrfSql::SOURCES.fetch(name).from, name
    end
  end

  def test_a_disabled_fulltext_source_leaves_its_three_ctes_out
    skip_without_database # the tag search's SQL comes from the Tag model, which loads on connecting

    query = every_source_query(disabled_sources: [:fulltext])

    assert_empty query.fulltext_ctes
    refute_match(/tsvector_matches|trigram_matches|fulltext_/, query.to_sql)
    assert_includes query.to_sql, "COALESCE(tr.id, vr.id, er.id) as id"
  end

  def test_every_source_disabled_leaves_none
    assert_empty every_source_query(disabled_sources: RrfSql::SOURCES.keys).sources
  end

  def test_an_unknown_disabled_source_changes_nothing
    skip_without_database # the tag search's SQL comes from the Tag model, which loads on connecting

    assert_equal every_source_query.to_sql, every_source_query(disabled_sources: [:graph]).to_sql
  end

  def test_named_entities_add_a_source_ranked_by_matches_with_ties_sharing_a_rank
    query = rrf_query(entity_values: '(7, 7), (9, 7)')
    source = RrfSql::SOURCES.fetch(:entities)

    assert_equal %w[fr er], query.sources.map(&:name)
    assert_includes source.ranked_cte, "SELECT id, entity_matches, DENSE_RANK() OVER (ORDER BY entity_matches DESC) as rank"
    assert_includes query.entity_candidates_cte, "JOIN (VALUES (7, 7), (9, 7)) AS named(member_id, entity_id)"
    assert_includes query.entity_candidates_cte, "AND n.x = 1"
    assert_includes query.to_sql, "COALESCE(1.0/(60 + fr.rank), 0) + COALESCE(1.0/(60 + er.rank), 0) as rrf_score"
  end

  def test_without_rarity_weighting_the_entity_search_is_the_count_based_one
    query = rrf_query(entity_values: '(7, 7), (9, 7)')

    refute query.rarity_weighting
    assert_same RrfSql::SOURCES.fetch(:entities), query.entity_source
    assert_equal <<~SQL.chomp, query.entity_candidates_cte
      entity_candidates AS (
        SELECT n.id, count(DISTINCT named.entity_id) as entity_matches
        FROM nodes n
        JOIN node_entities ne ON ne.node_id = n.id
        JOIN (VALUES (7, 7), (9, 7)) AS named(member_id, entity_id) ON named.member_id = ne.entity_id
        WHERE n.deleted_at IS NULL
        AND n.x = 1
        GROUP BY n.id
        ORDER BY entity_matches DESC, n.id DESC
        LIMIT 30
      )
    SQL
    refute_includes query.to_sql, 'entity_weight'
  end

  def test_rarity_weighting_ranks_the_entity_source_on_the_weight
    skip_without_database # the mention count's SQL comes from the Entity model, which loads on connecting

    query = rrf_query(entity_values: '(7, 7), (9, 7)').with(rarity_weighting: true)
    rarity = HTM::LongTermMemory::EntityRarity

    assert_equal 'entity_weight', query.entity_source.order
    assert_equal RrfSql::SOURCES.fetch(:entities).with(order: 'entity_weight'), query.sources.last
    assert_equal rarity.ctes(entity_values: '(7, 7), (9, 7)', additional_sql_n: 'AND n.x = 1', candidate_limit: 30),
                 query.entity_candidates_cte
    assert_includes query.to_sql, "SELECT id, entity_matches, DENSE_RANK() OVER (ORDER BY entity_weight DESC) as rank"
    assert_includes query.to_sql, 'COALESCE(rrf.entity_matches, 0) as entity_matches'
    assert_equal 1, query.to_sql.scan(/^WITH /).size
  end

  def test_rarity_weighting_changes_nothing_without_named_entities
    query = rrf_query.with(rarity_weighting: true)

    assert_nil query.entity_candidates_cte
    assert_equal %w[fr], query.sources.map(&:name)
  end

  def test_without_named_entities_the_query_has_no_entity_search
    skip_without_database # the tag search's SQL comes from the Tag model, which loads on connecting

    assert_nil rrf_query.entity_candidates_cte
    assert_includes rrf_query.to_sql, 'ORDER BY rrf.rrf_score DESC, rrf.id DESC'
    refute_includes rrf_query(embedding_literal: "'e'", tag_literals: "'t'").to_sql, 'entity'
  end

  def test_entity_signal_pairs_each_family_member_with_its_entity
    entity = Struct.new(:id, :family_ids)
    signal = HTM::LongTermMemory::HybridSearch::EntitySignal

    assert_equal '(7, 7), (9, 7), (4, 4)', signal.values([entity.new(7, [7, 9]), entity.new(4, [4])])
    assert_nil signal.values([])
  end

  def test_sources_follow_the_available_components
    assert_equal %w[fr], rrf_query.sources.map(&:name)
    assert_equal %w[fr tr vr], rrf_query(embedding_literal: "'e'", tag_literals: "'t'").sources.map(&:name)
    assert_equal %w[fr vr], rrf_query(embedding_literal: "'e'").sources.map(&:name)
  end

  def test_join_key
    query = rrf_query

    assert_nil query.join_key([])
    assert_equal 'fr.id', query.join_key(%w[fr.id])
    assert_equal 'COALESCE(fr.id, tr.id)', query.join_key(%w[fr.id tr.id])
  end

  def test_from_clause_joins_each_source_on_the_ones_before
    from = rrf_query(embedding_literal: "'e'", tag_literals: "'t'").from_clause

    assert_equal "fulltext_ranked fr\n      FULL OUTER JOIN tag_ranked tr ON fr.id = tr.id\n      " \
                 "FULL OUTER JOIN vector_ranked vr ON COALESCE(fr.id, tr.id) = vr.id", from
  end

  def test_source_rank_term_and_ranked_cte
    source = RrfSql::SOURCES.fetch(:vector)

    assert_equal "COALESCE(1.0/(60 + vr.rank), 0)", source.rank_term
    assert_includes source.ranked_cte, "SELECT id, similarity, ROW_NUMBER() OVER (ORDER BY similarity DESC, id DESC) as rank"
    assert_equal 'vector_ranked vr', source.from_entry(nil)
  end

  # HybridSearch::RrfRows

  def test_rrf_row_normalization
    row = RrfRows.normalize({ id: 1, rrf_score: 0.5, fulltext_rank: 2, matched_tags: '{a:b}', tag_rank: 1 },
                            TagDepth.map(['a:b']))

    assert_equal %w[fulltext tags], row['sources']
    assert_equal ['a:b'], row['matched_tags']
    assert_in_delta 1.0, row['tag_depth_score']
    assert_in_delta 0.0, row['similarity']
    assert_nil row['vector_rank']
    assert row.key?('vector_rank')
    assert_equal [nil, 0], row.values_at('entity_rank', 'entity_matches')
    assert_equal %w[fulltext entities], RrfRows.normalize({ id: 1, fulltext_rank: 2, entity_rank: 1, entity_matches: 2 }, {})['sources']
  end

  def test_rrf_row_numbers_are_floats_and_an_integer
    numbers = RrfRows.numbers('similarity' => '0.25', 'rrf_score' => 1, 'entity_matches' => '2')

    assert_equal({ 'similarity' => 0.25, 'text_rank' => 0.0, 'entity_matches' => 2, 'relationship_weight' => 0.0, 'rrf_score' => 1.0 }, numbers)
    assert_instance_of Float, numbers['rrf_score']
  end

  def test_parse_pg_array_literal
    assert_equal [], RrfRows.parse_pg_array_literal('')
    assert_equal ['x'], RrfRows.parse_pg_array_literal('x')
    assert_equal %w[a b], RrfRows.parse_pg_array_literal('{"a",b}')
  end

  # HybridSearch::TagDepth

  def test_tag_depth_map_keeps_the_deepest_tag
    depth_map = TagDepth.map(%w[a:b a:b:c])

    assert_equal({ depth: 2, max_depth: 3 }, depth_map['a:b'])
  end

  def test_tag_score_of_a_parent_tag
    depth_map = TagDepth.map(%w[a:b:c])

    assert_in_delta 1.0 / 3, TagDepth.tag_score('a', depth_map)
    assert_in_delta 0.0, TagDepth.parent_score('z', depth_map)
  end

  # HybridSearch::RrfMerger

  def test_rrf_merger_sums_ranks_across_sources
    merged = HTM::LongTermMemory::HybridSearch::RrfMerger.new
                                                         .add('vector', [{ 'id' => 1, 'similarity' => 0.9 }])
                                                         .add('fulltext', [{ 'id' => 2 }, { 'id' => 1, 'text_rank' => 2.0 }])
                                                         .results

    assert_equal([1, 2], merged.map { it['id'] })
    first = merged.first
    assert_in_delta (1.0 / 61) + (1.0 / 62), first['rrf_score']
    assert_equal %w[vector fulltext], first['sources']
    assert_equal 2, first['fulltext_rank']
    assert_in_delta 2.0, first['text_rank']
  end
end
