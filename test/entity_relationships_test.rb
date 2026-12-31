# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# HTM::Jobs::GenerateRelationshipsJob: edges from shared entities, and how
# they combine with edges from similar embeddings
class EntityRelationshipsTest < Minitest::Test
  include ExactNeighbors
  include EntityTestSupport

  JOB = HTM::Jobs::GenerateRelationshipsJob

  # Dimensions no other test's embeddings use: the mock embeddings fill the
  # first 768 (1536 at most), other tests use 1960 and up
  OWN_DIMENSIONS = (1536...1960)

  # combine (no database)

  def test_combine_keeps_the_higher_score_and_its_origin
    edges = JOB.combine({ 'embedding_similarity' => [{ target_id: 1, weight: 0.2 }, { target_id: 2, weight: 0.9 }],
                          'entity_cooccurrence' => [{ target_id: 1, weight: 0.5 }, { target_id: 3, weight: 0.4 }] })

    assert_equal [{ target_id: 2, weight: 0.9, origin: 'embedding_similarity' },
                  { target_id: 1, weight: 0.5, origin: 'entity_cooccurrence' },
                  { target_id: 3, weight: 0.4, origin: 'entity_cooccurrence' }], edges
  end

  def test_combine_gives_a_tie_to_the_first_source_and_honours_the_limit
    scored = { 'embedding_similarity' => [{ target_id: 1, weight: 0.5 }, { target_id: 2, weight: 0.3 }],
               'entity_cooccurrence' => [{ target_id: 1, weight: 0.5 }] }

    assert_equal [{ target_id: 1, weight: 0.5, origin: 'embedding_similarity' }], JOB.combine(scored, limit: 1)
    assert_empty JOB.combine({ 'embedding_similarity' => [], 'entity_cooccurrence' => [] })
  end

  # entity edges

  def test_nodes_sharing_an_entity_get_an_edge_in_both_directions
    globex = entity('Globex', type: 'organization')
    first = node('Globex signed')
    second = node('Globex paid')
    [first, second].each { mention(it, globex) }

    JOB.perform(node_id: first.id)

    assert_equal [['entity_cooccurrence', 1.0, 'related_to']], edge(first, second)
    assert_equal edge(first, second), edge(second, first)
  end

  def test_the_weight_is_the_jaccard_similarity_of_the_entities
    alice = entity('Alice Chen')
    bob = entity('Bob Ruiz')
    globex = entity('Globex', type: 'organization')
    first = node('Alice and Globex')
    second = node('Bob, Alice and Globex')
    [alice, globex].each { mention(first, it) }
    [alice, bob, globex].each { mention(second, it) }
    mention(first, alice, surface_text: 'Dr. Chen')

    JOB.perform(node_id: first.id)

    assert_in_delta 2.0 / 3, edge(first, second).first[1], 0.001
  end

  def test_a_merged_entity_counts_as_the_entity_standing_for_it
    alice = entity('Alice Chen')
    old = entity('A. Chen')
    first = node('Alice Chen spoke')
    second = node('A. Chen replied')
    mention(first, alice)
    mention(second, old)

    JOB.perform(node_id: first.id)
    assert_empty edge(first, second)

    old.merge_into!(alice)
    JOB.perform(node_id: first.id)

    assert_equal [['entity_cooccurrence', 1.0, 'related_to']], edge(first, second)
  end

  def test_soft_deleted_nodes_and_entities_give_no_entity_edge
    globex = entity('Globex', type: 'organization')
    gone = entity('Gone Corp', type: 'organization')
    first = node('Globex and Gone Corp')
    deleted = node('Globex left')
    other = node('Gone Corp left')
    [globex, gone].each { mention(first, it) }
    mention(deleted, globex)
    mention(other, gone)
    deleted.soft_delete!
    gone.soft_delete!

    JOB.perform(node_id: first.id)

    assert_equal 0, HTM::Models::NodeRelationship.where(source_id: first.id).count
  end

  def test_a_node_without_entities_or_an_embedding_gets_no_edges
    lonely = node('Nothing in common')

    JOB.perform(node_id: lonely.id)

    assert_equal 0, HTM::Models::NodeRelationship.where(source_id: lonely.id).count
  end

  # embeddings and entities together

  def test_the_stronger_source_gives_the_edge_its_weight_and_origin
    globex = entity('Globex', type: 'organization')
    first = node('First', **embedded([1.0, 0.0]))
    by_embedding = node('Second', **embedded([1.0, 0.0]))
    by_entity = node('Third', **embedded([0.8, 0.6]))
    [first, by_embedding, by_entity].each { mention(it, globex) }
    mention(by_embedding, entity('Alice Chen'))

    JOB.perform(node_id: first.id)

    assert_in_delta 1.0, edge(first, by_embedding).first[1], 0.001
    assert_equal 'embedding_similarity', edge(first, by_embedding).first[0]
    assert_equal [['entity_cooccurrence', 1.0, 'related_to']], edge(first, by_entity)
  end

  def test_a_node_gets_its_embedding_neighbors_and_its_entity_edges
    globex = entity('Globex', type: 'organization')
    first = node('First', **embedded([1.0, 0.0]))
    similar = node('Similar', **embedded([0.8, 0.6]))
    sharing = Array.new(3) { node("Sharing #{it}") }
    [first, *sharing].each { mention(it, globex) }

    HTM.configuration.stub(:relationship_max_neighbors, 1) { JOB.perform(node_id: first.id) }

    assert_equal 'embedding_similarity', edge(first, similar).first[0]
    assert_equal 4, HTM::Models::NodeRelationship.where(source_id: first.id).count
  end

  def test_a_rerun_refreshes_the_origin_of_an_edge
    globex = entity('Globex', type: 'organization')
    first = node('First', **embedded([1.0, 0.0]))
    second = node('Second', **embedded([0.8, 0.6]))
    JOB.perform(node_id: first.id)
    before = edge(first, second)

    [first, second].each { mention(it, globex) }
    JOB.perform(node_id: first.id)

    assert_equal 'embedding_similarity', before.first[0]
    assert_in_delta 0.8, before.first[1], 0.001
    assert_equal [['entity_cooccurrence', 1.0, 'related_to']], edge(first, second)
  end

  def test_the_model_accepts_the_entity_origin
    assert_includes HTM::Models::NodeRelationship::ORIGINS, 'entity_cooccurrence'
    assert_equal HTM::Jobs::GenerateRelationshipsJob::ORIGINS, HTM::Models::NodeRelationship::ORIGINS.first(2)
  end

  private

  # Node attributes for an embedding of [x, y] in two dimensions picked for
  # this test alone, so that no other node (left by another test, or stored
  # by a run beside this one) is near its nodes and takes a neighbor's place
  def embedded(values)
    @dimensions ||= OWN_DIMENSIONS.to_a.sample(2)
    vector = Array.new(@dimensions.max + 1, 0.0)
    @dimensions.zip(values) { |dimension, value| vector[dimension] = value }
    { embedding: HTM::SqlBuilder.sanitize_embedding(vector), embedding_dimension: vector.size }
  end

  # [origin, weight, rel_type] of each edge from one node to another
  def edge(from, to)
    HTM::Models::NodeRelationship.where(source_id: from.id, target_id: to.id).select_map(%i[origin weight rel_type])
  end
end
