# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../entity_test_support'
require 'minitest/mock'

# HTM::Robots::EntityAgreement, and the two teams that judge pairs by it
class RobotsEntityAgreementTest < Minitest::Test
  include EntityTestSupport

  AGREEMENT = HTM::Robots::EntityAgreement
  Named     = Struct.new(:id, :entity_type)

  ALICE  = Named.new(1, 'person')
  BOB    = Named.new(2, 'person')
  GLOBEX = Named.new(3, 'organization')
  BERLIN = Named.new(4, 'location')

  # Fails the test when a team asks for a robot
  class NoRobot
    def run(*, **) = raise('no robot should be asked')
  end

  # predicates (no database)

  def test_lists_disagree_when_each_names_a_different_entity_of_one_type
    assert pair([ALICE, GLOBEX], [BOB, GLOBEX]).disagree?
  end

  def test_a_list_that_only_adds_entities_does_not_disagree
    refute pair([ALICE], [ALICE, GLOBEX]).disagree?
    refute pair([ALICE, BOB], [ALICE]).disagree?
  end

  def test_different_entities_of_different_types_do_not_disagree
    refute pair([ALICE], [BERLIN]).disagree?
  end

  def test_nothing_disagrees_with_a_list_without_entities
    refute pair([], [ALICE]).disagree?
    refute pair([], []).disagree?
  end

  def test_share_and_comparable
    assert pair([ALICE, GLOBEX], [GLOBEX]).share?
    refute pair([ALICE], [BOB]).share?
    assert pair([ALICE], [BOB]).comparable?
    refute pair([ALICE], []).comparable?
  end

  def test_unrelated_needs_entities_on_both_sides_and_none_in_common
    assert pair([ALICE], [BOB]).unrelated?
    refute pair([ALICE], [ALICE, BOB]).unrelated?
    refute pair([ALICE], []).unrelated?
  end

  def test_types_only_in
    assert_equal %w[person], AGREEMENT.types_only_in([ALICE, GLOBEX], [GLOBEX])
  end

  def test_related_ids_drop_only_the_unrelated_nodes
    entities = { 10 => [ALICE], 11 => [BOB], 12 => [ALICE, BOB], 13 => [] }

    assert_equal [12, 13, 14], AGREEMENT.related_ids(10, [11, 12, 13, 14], entities)
    assert_equal [11, 12], AGREEMENT.related_ids(99, [11, 12], entities)
  end

  # lookups

  def test_entities_by_node_gives_canonical_entities_once_each
    alice = entity('Alice Chen')
    old   = entity('A. Chen')
    old.merge_into!(alice)
    memory = node('Alice and A. Chen')
    plain  = node('Nobody named')
    mention(memory, alice)
    mention(memory, old)

    found = AGREEMENT.entities_by_node([memory.id, plain.id])

    assert_equal [alice.id], found[memory.id].map(&:id)
    assert_empty found[plain.id]
  end

  def test_mentioned_ids_are_the_stored_entity_ids_by_node
    alice = entity('Alice Chen')
    old   = entity('A. Chen')
    old.merge_into!(alice)
    memory = node('Alice and A. Chen')
    plain  = node('Nobody named')
    mention(memory, alice)
    mention(memory, alice, surface_text: 'Alice')
    mention(memory, old)

    found = AGREEMENT.mentioned_ids([memory.id, plain.id])

    assert_equal [memory.id], found.keys
    assert_equal [alice.id, old.id].sort, found[memory.id].sort
  end

  def test_entities_by_node_leaves_out_soft_deleted_entities
    gone   = entity('Gone Person')
    memory = node('Gone Person was here')
    mention(memory, gone)
    gone.soft_delete!

    assert_empty AGREEMENT.entities_by_node([memory.id])[memory.id]
    assert_equal({}, AGREEMENT.entities_by_node([]))
  end

  def test_nodes_disagree_reads_the_mentions
    first = about('Alice Chen')
    second = about('Bob Ruiz')
    same = about('Alice Chen')

    assert AGREEMENT.nodes_disagree?(first.id, second.id)
    refute AGREEMENT.nodes_disagree?(first.id, same.id)
    refute AGREEMENT.nodes_disagree?(first.id, node('No one').id)
    refute AGREEMENT.nodes_disagree?(first.id, nil)
  end

  # consolidator

  def test_the_consolidator_vetoes_a_close_pair_about_different_people_without_a_robot
    first = about('Alice Chen')
    second = about('Bob Ruiz')
    team = consolidator
    pair = { node_id: first.id, other_id: second.id, distance: 0.01 }

    refute team.needs_robot?(pair)
    team.stub(:pending, [pair]) { assert_equal 1, team.work_once(limit: 1) }

    assert reviewed?(first, 'consolidator')
    assert_nil second.refresh.deleted_at
  end

  def test_the_consolidator_still_sends_pairs_that_agree_or_have_no_entities
    first = about('Alice Chen')
    same = about('Alice Chen')
    plain = node('No names here')
    other = node('None here either')
    team = consolidator

    assert team.needs_robot?(node_id: first.id, other_id: same.id, distance: 0.01)
    assert team.needs_robot?(node_id: plain.id, other_id: other.id, distance: 0.01)
    assert team.needs_robot?(node_id: first.id, other_id: plain.id, distance: 0.01)
  end

  # contradiction detector

  def test_the_contradiction_detector_clears_neighbors_that_share_no_entity
    alice_berlin = about('Alice Chen')
    alice_lisbon = about('Alice Chen')
    bob_lisbon = about('Bob Ruiz')
    plain = node('Somebody moved')
    team  = detector

    cases = with_neighbors(alice_berlin => [alice_lisbon, bob_lisbon, plain], bob_lisbon => [alice_berlin]) { team.pending(5) }

    assert_equal [{ node_id: alice_berlin.id, others: [alice_lisbon.id, plain.id] }, { node_id: bob_lisbon.id, others: [] }], cases
    refute team.needs_robot?(cases.last)
  end

  def test_the_contradiction_detector_stamps_a_cleared_node_without_a_robot
    alice = about('Alice Chen')
    bob = about('Bob Ruiz')
    team = detector

    handled = with_neighbors(alice => [bob]) { team.work_once(limit: 5) }

    assert_equal 1, handled
    assert reviewed?(alice, 'contradiction_detector')
  end

  def test_the_contradiction_detector_is_unchanged_for_nodes_without_entities
    first = node('The limit is 100')
    second = node('The limit is 200')

    cases = with_neighbors(first => [second]) { detector.pending(5) }

    assert_equal [{ node_id: first.id, others: [second.id] }], cases
  end

  private

  def pair(first, second) = AGREEMENT::Pair.new(first:, second:)

  # A node mentioning the entity called +name+ (created on first use)
  def about(name)
    found = HTM::Models::Entity.lookup(named(name), type: 'person') || entity(name)
    node("#{name} moved #{SecureRandom.hex(3)}").tap { mention(it, found) }
  end

  def consolidator = HTM::Robots::Teams::Consolidator.new(settings: HTM::Robots.settings, robot_factory: ->(_) { NoRobot.new })

  def detector = HTM::Robots::Teams::ContradictionDetector.new(settings: HTM::Robots.settings, robot_factory: ->(_) { NoRobot.new })

  # Runs the block with the nearest-neighbor query answering +neighbors+
  # ({ node => [neighbor nodes] }), every neighbor in the band and sharing a tag
  def with_neighbors(neighbors, &)
    rows = neighbors.flat_map do |memory, near|
      near.map { { node_id: memory.id, neighbor_id: it.id, distance: 0.15, shared_tags: 1 } }
    end
    HTM::Robots::Neighbors.stub(:unreviewed_with_nearest, rows, &)
  end

  def reviewed?(memory, team)
    !HTM.db[:nodes].where(id: memory.id).get(Sequel.lit("metadata->'robot_review'->>?", team)).nil?
  end
end
