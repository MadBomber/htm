# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'entity_test_support'

# HTM::EntityPropagation: propositions inherit the entities of their source
class EntityPropagationTest < Minitest::Test
  include EntityTestSupport

  # to_propositions

  def test_a_proposition_naming_the_entity_inherits_it
    alice = entity('Alice Chen')
    source = node('Alice Chen moved to Berlin')
    mention(source, alice, confidence: 0.9)
    fact = proposition("#{alice.name} lives in Berlin now.", source)

    linked = HTM::EntityPropagation.to_propositions(source)

    inherited = HTM::Models::NodeEntity.first(node_id: fact.id)

    assert_equal 1, linked
    assert_equal [alice.id, alice.name, 0], inherited.values.values_at(:entity_id, :surface_text, :start_offset)
    assert_in_delta 0.9, inherited.confidence
  end

  def test_a_proposition_matches_an_alias_or_a_source_surface_text
    alice = entity('Alice Chen')
    alice.add_alias(named('Dr. Chen'))
    source = node('She moved')
    mention(source, alice, surface_text: 'Ali')
    by_alias = proposition("#{named('dr. chen')} moved.", source)
    by_surface = proposition('It is said that Ali moved.', source)

    HTM::EntityPropagation.to_propositions(source)

    assert_equal [alice.id], by_alias.entities.map(&:id)
    assert_equal ['Ali'], HTM::Models::NodeEntity.where(node_id: by_surface.id).select_map(:surface_text)
  end

  def test_a_proposition_that_does_not_name_the_entity_inherits_nothing
    source = node('Alice Chen moved to Berlin')
    mention(source, entity('Alice Chen'))
    fact = proposition('Berlin is a city.', source)

    assert_equal 0, HTM::EntityPropagation.to_propositions(source)
    assert_empty fact.entities
  end

  def test_propagating_twice_changes_nothing
    alice = entity('Alice Chen')
    source = node('Alice Chen moved')
    mention(source, alice)
    fact = proposition("#{alice.name} moved.", source)

    2.times { HTM::EntityPropagation.to_propositions(source) }

    assert_equal 1, HTM::Models::NodeEntity.where(node_id: fact.id).count
  end

  def test_a_source_without_mentions_propagates_nothing
    source = node('Nothing named here')
    proposition('Nothing is named.', source)

    assert_equal 0, HTM::EntityPropagation.to_propositions(source)
  end

  def test_soft_deleted_propositions_are_left_alone
    alice = entity('Alice Chen')
    source = node('Alice Chen moved')
    mention(source, alice)
    fact = proposition("#{alice.name} moved.", source)
    fact.soft_delete!

    assert_equal 0, HTM::EntityPropagation.to_propositions(source)
  end

  # inherit

  def test_inherit_reads_every_source_of_a_proposition
    alice = entity('Alice Chen')
    globex = entity('Globex', type: 'organization')
    first = node('Alice Chen')
    second = node('Globex')
    mention(first, alice)
    mention(second, globex)
    fact = proposition("#{alice.name} joined #{globex.name}.", first)
    HTM::Models::NodeLink.link(from: fact.id, to: second.id, kind: :derived_from)

    linked = HTM::EntityPropagation.inherit(fact)

    assert_equal [alice.id, globex.id].sort, linked.map(&:entity_id).sort
  end

  def test_candidates_gather_names_and_the_best_confidence
    alice = entity('Alice Chen')
    alice.add_alias(named('Dr. Chen'))
    source = node('Ali, Alice Chen')
    mention(source, alice, confidence: 0.4)
    mention(source, alice, surface_text: 'Ali', confidence: 0.8)

    candidate = HTM::EntityPropagation.candidates_for([source.id]).first

    assert_equal [alice.name, named('Dr. Chen'), 'Ali'], candidate.names
    assert_in_delta 0.8, candidate.confidence
  end

  # retract

  def test_retract_removes_the_inherited_mentions_of_a_sources_propositions
    alice = entity('Alice Chen')
    globex = entity('Globex', type: 'organization')
    source = node('Alice Chen joined Globex')
    fact = proposition('Alice Chen joined Globex in May', source)
    [source, fact].each { |memory| [alice, globex].each { mention(memory, it) } }

    removed = HTM::EntityPropagation.retract(source.id, alice)

    assert_equal 1, removed
    assert_equal [globex.id], fact.entities.map(&:id)
    assert_equal [alice.id, globex.id].sort, source.entities.map(&:id).sort, 'the source is the caller\'s to change'
  end

  def test_retract_keeps_a_mention_another_source_still_gives
    alice = entity('Alice Chen')
    source = node('Alice Chen joined')
    other = node('Alice Chen stayed')
    fact = proposition('Alice Chen is here', source)
    HTM::Models::NodeLink.link(from: fact.id, to: other.id, kind: :derived_from, process: :proposition_job)
    [source, other, fact].each { mention(it, alice) }

    assert_equal 0, HTM::EntityPropagation.retract(source.id, alice)
    assert_equal [alice.id], fact.entities.map(&:id)
  end

  def test_retract_covers_the_family_of_the_entity
    alice = entity('Alice Chen')
    short = entity('A. Chen')
    source = node('A. Chen joined')
    fact = proposition('A. Chen is here', source)
    mention(fact, short)
    short.merge_into!(alice)

    assert_equal 1, HTM::EntityPropagation.retract(source.id, alice)
    assert_empty fact.entities
  end

  def test_remove_entity_reaches_the_nodes_propositions
    htm = HTM.new(robot_name: "propagation-#{@marker}")
    alice = entity('Alice Chen')
    source = node('Alice Chen joined')
    fact = proposition('Alice Chen is here', source)
    [source, fact].each { mention(it, alice) }

    assert_equal 1, htm.remove_entity(source.id, alice.name)
    assert_empty fact.entities
  ensure
    HTM::Models::Robot.where(name: "propagation-#{@marker}").delete
  end
end
