# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# Hybrid search's relationship source: the walk along node_relationships
# from the best vector matches (HTM::LongTermMemory::RelationshipWalk)
class RelationshipWalkTest < Minitest::Test
  include EntityTestSupport
  include ExactNeighbors

  Walk = HTM::LongTermMemory::RelationshipWalk

  # Embeds every query as the first axis
  module FirstAxis
    def self.embed(_text) = [1.0, 0.0]
  end

  # An embedding service that finds no embedding
  module NoEmbedding
    def self.embed(_text) = []
  end

  # Cosine similarity to FirstAxis => an embedding that has it
  def self.vector(similarity) = [similarity, Math.sqrt(1.0 - (similarity**2))]

  def setup
    super
    @ltm = HTM::LongTermMemory.new(HTM::Database.default_config, cache_size: 0)
    walk(recall_enabled: true, seed_limit: 5, seed_min_similarity: 0.6, max_neighbors_per_seed: 5)
    @seed = memory('outage caused by an expired certificate', similarity: 0.9)
  end

  # settings

  def test_the_walk_is_off_by_default
    refute HTM::Config.new.relationship_recall_enabled
    assert_nil Walk.configured(HTM::Config.new)
  end

  def test_the_settings_reach_the_walk
    assert_equal Walk.new(seed_limit: 5, min_similarity: 0.6, max_neighbors: 5), Walk.configured
  end

  def test_settings_out_of_range_are_refused
    { seed_limit: 0, max_neighbors_per_seed: -1, seed_min_similarity: 1.5 }.each do |name, value|
      config = HTM::Config.new
      config.relationships[name] = value

      error = assert_raises(Anyway::Config::ValidationError) { config.validate_settings! }
      assert_includes error.message, "relationships.#{name}"
    end
  end

  # what it finds

  def test_a_memory_only_an_edge_leads_to_is_found
    renewal = memory('renewed by a cron job on the ops host')
    relate(@seed, renewal, 0.8)

    row = found[renewal.id]

    assert_equal ['relationships'], row['sources']
    assert_equal [1, 0.8], row.values_at('relationship_rank', 'relationship_weight')
  end

  def test_an_edge_is_followed_from_either_end
    from_seed = memory('edge from the seed')
    to_seed = memory('edge to the seed')
    relate(@seed, from_seed, 0.5)
    relate(to_seed, @seed, 0.5)

    assert_equal [1, 1], ranks(from_seed, to_seed)
  end

  def test_an_edge_stored_both_ways_counts_once
    both_ways = memory('stored both ways')
    relate(@seed, both_ways, 0.6)
    relate(both_ways, @seed, 0.6)

    assert_in_delta 0.6, found[both_ways.id]['relationship_weight']
  end

  def test_a_memory_tied_to_several_seeds_outranks_one_tied_to_one
    second = memory('second seed', similarity: 0.8)
    tied_once = memory('tied once')
    tied_twice = memory('tied twice')
    relate(@seed, tied_once, 0.7)
    [@seed, second].each { relate(it, tied_twice, 0.5) }

    assert_equal [2, 1], ranks(tied_once, tied_twice)
    assert_in_delta 1.0, found[tied_twice.id]['relationship_weight']
  end

  def test_it_goes_one_hop_only
    near = memory('one hop away')
    far = memory('two hops away')
    relate(@seed, near, 0.9)
    relate(near, far, 0.9)

    assert_equal [1, nil], ranks(near, far)
  end

  # bounds

  def test_a_match_below_the_floor_is_no_seed
    weak = memory('weak match', similarity: 0.5)
    tied = memory('tied to the weak match')
    relate(weak, tied, 0.9)

    assert_equal [nil], ranks(tied)
  end

  def test_the_number_of_seeds_is_bounded
    walk(seed_limit: 1)
    second = memory('second seed', similarity: 0.8)
    tied = memory('tied to the second seed')
    relate(second, tied, 0.9)

    assert_equal [nil], ranks(tied)
  end

  def test_the_neighbors_of_a_seed_are_bounded_heaviest_first
    walk(max_neighbors_per_seed: 1)
    light = memory('light edge')
    heavy = memory('heavy edge')
    relate(@seed, light, 0.3)
    relate(@seed, heavy, 0.4)

    assert_equal [nil, 1], ranks(light, heavy)
  end

  # filters

  def test_forgotten_and_filtered_memories_are_not_reached_and_take_no_place
    walk(max_neighbors_per_seed: 1)
    forgotten = memory('forgotten')
    elsewhere = node('other metadata')
    kept = memory('kept')
    { forgotten => 0.9, elsewhere => 0.8, kept => 0.3 }.each { |other, weight| relate(@seed, other, weight) }
    forgotten.soft_delete!

    assert_equal [nil, nil, 1], ranks(forgotten, elsewhere, kept)
  end

  # when it takes no part

  def test_it_is_skipped_when_off_or_disabled_or_without_a_query_embedding
    tied = memory('tied')
    relate(@seed, tied, 0.9)

    assert_equal [nil], ranks(tied, embedding_service: NoEmbedding)
    HTM.config.search.disabled_sources = [:relationships]
    assert_equal [nil], ranks(tied)
    HTM.config.search.disabled_sources = []
    walk(recall_enabled: false)
    assert_equal [nil], ranks(tied)
  end

  def test_the_settings_are_part_of_the_cache_key
    @ltm = HTM::LongTermMemory.new(HTM::Database.default_config)
    tied = memory('tied')
    relate(@seed, tied, 0.9)
    assert_equal [1], ranks(tied)

    walk(recall_enabled: false)

    assert_equal [nil], ranks(tied)
  end

  # explain

  def test_explain_shows_the_walk
    tied = memory('tied')
    relate(@seed, tied, 0.25)

    explain = found(explain: true)[tied.id]['explain']

    assert_equal({ 'relationships' => { 'rank' => 1, 'score' => 0.25, 'score_name' => 'relationship_weight', 'rrf_term' => 1.0 / 61 } },
                 explain['searches'])
    assert_in_delta 1.0 / 61, explain['rrf_score']
  end

  private

  def walk(**settings) = settings.each { |key, value| HTM.config.relationships[key] = value }

  # A node found() can return; with +similarity+, the vector search finds it
  def memory(text, similarity: nil)
    embedding = similarity && HTM::SqlBuilder.sanitize_embedding(self.class.vector(similarity))
    node(text, metadata: Sequel.pg_jsonb('walk' => @marker), embedding:, embedding_dimension: (2 if embedding))
  end

  def relate(from, to, weight)
    HTM::Models::NodeRelationship.create(source_id: from.id, target_id: to.id, rel_type: 'related_to', origin: 'explicit', weight:)
  end

  # @return [Hash{Integer => Hash}] this test's rows by node id, for a query no text matches
  def found(embedding_service: FirstAxis, **)
    filters = HTM::SearchFilters.build(metadata: { 'walk' => @marker })
    @ltm.search_hybrid(query: 'xylophone', limit: 50, embedding_service:, filters:, **).to_h { [it['id'], it] }
  end

  def ranks(*nodes, **)
    rows = found(**)
    nodes.map { rows.dig(it.id, 'relationship_rank') }
  end
end
