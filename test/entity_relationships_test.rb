# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# HTM::Jobs::GenerateRelationshipsJob: edges from shared entities, and how
# they combine with edges from shared tags
class EntityRelationshipsTest < Minitest::Test
  include EntityTestSupport

  JOB = HTM::Jobs::GenerateRelationshipsJob

  def teardown
    HTM::Models::Tag.dataset.unfiltered.where(Sequel.like(:name, "#{tag_prefix}%")).delete if @marker && database_available?
    super
  end

  # combine (no database)

  def test_combine_keeps_the_higher_score_and_its_origin
    edges = JOB.combine({ 'tag_cooccurrence' => [{ target_id: 1, weight: 0.2 }, { target_id: 2, weight: 0.9 }],
                          'entity_cooccurrence' => [{ target_id: 1, weight: 0.5 }, { target_id: 3, weight: 0.4 }] })

    assert_equal [{ target_id: 2, weight: 0.9, origin: 'tag_cooccurrence' },
                  { target_id: 1, weight: 0.5, origin: 'entity_cooccurrence' },
                  { target_id: 3, weight: 0.4, origin: 'entity_cooccurrence' }], edges
  end

  def test_combine_gives_a_tie_to_the_first_source_and_honours_the_limit
    scored = { 'tag_cooccurrence' => [{ target_id: 1, weight: 0.5 }, { target_id: 2, weight: 0.3 }],
               'entity_cooccurrence' => [{ target_id: 1, weight: 0.5 }] }

    assert_equal [{ target_id: 1, weight: 0.5, origin: 'tag_cooccurrence' }], JOB.combine(scored, limit: 1)
    assert_empty JOB.combine({ 'tag_cooccurrence' => [], 'entity_cooccurrence' => [] })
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

  def test_a_node_without_entities_or_tags_gets_no_edges
    lonely = node('Nothing in common')

    JOB.perform(node_id: lonely.id)

    assert_equal 0, HTM::Models::NodeRelationship.where(source_id: lonely.id).count
  end

  # tags and entities together

  def test_the_stronger_source_gives_the_edge_its_weight_and_origin
    globex = entity('Globex', type: 'organization')
    first = node('First')
    by_tags = node('Second')
    by_entity = node('Third')
    [first, by_tags, by_entity].each { mention(it, globex) }
    mention(by_tags, entity('Alice Chen'))
    tag(first, 'shared')
    tag(by_tags, 'shared')
    tag(by_entity, 'shared', 'other')

    JOB.perform(node_id: first.id)

    assert_equal [['tag_cooccurrence', 1.0, 'related_to']], edge(first, by_tags)
    assert_equal [['entity_cooccurrence', 1.0, 'related_to']], edge(first, by_entity)
  end

  def test_a_rerun_refreshes_the_origin_of_an_edge
    globex = entity('Globex', type: 'organization')
    first = node('First')
    second = node('Second')
    [first, second].each { tag(it, 'shared') }
    tag(second, 'other')
    JOB.perform(node_id: first.id)
    before = edge(first, second)

    [first, second].each { mention(it, globex) }
    JOB.perform(node_id: first.id)

    assert_equal [['tag_cooccurrence', 0.5, 'related_to']], before
    assert_equal [['entity_cooccurrence', 1.0, 'related_to']], edge(first, second)
  end

  def test_the_model_accepts_the_entity_origin
    assert_includes HTM::Models::NodeRelationship::ORIGINS, 'entity_cooccurrence'
    assert_equal HTM::Jobs::GenerateRelationshipsJob::ORIGINS, HTM::Models::NodeRelationship::ORIGINS.first(2)
  end

  private

  def tag_prefix = "entrel#{@marker.downcase}"

  def tag(memory, *names)
    names.each do |name|
      found = HTM::Models::Tag.find_or_create(name: "#{tag_prefix}:#{name}")
      HTM::Models::NodeTag.create(node_id: memory.id, tag_id: found.id)
    end
  end

  # [origin, weight, rel_type] of each edge from one node to another
  def edge(from, to)
    HTM::Models::NodeRelationship.where(source_id: from.id, target_id: to.id).select_map(%i[origin weight rel_type])
  end
end
