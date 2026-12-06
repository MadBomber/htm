# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../entity_test_support'

# HTM::Robots::Actions for entities: merge, alias, keep separate, review stamps
class RobotsEntityActionsTest < Minitest::Test
  include EntityTestSupport

  ACTIONS = HTM::Robots::Actions

  # merge_entities

  def test_merge_entities_makes_one_entity_stand_for_the_other
    alice = entity('Alice Chen')
    old = entity('A. Chen')
    memory = node('A. Chen spoke')
    mention(memory, old)

    result = ACTIONS.merge_entities(from_id: old.id, into_id: alice.id)

    assert_equal({ merged: old.id, into: alice.id }, result)
    assert_equal alice.id, HTM::Models::Entity.lookup(named('A. Chen'), type: :person).id
    assert_equal [memory.id], alice.nodes.select_map(HTM::Models::Node::ID)
  end

  def test_a_merge_is_undone_by_unmerge
    alice = entity('Alice Chen')
    old = entity('A. Chen')
    memory = node('A. Chen spoke')
    mention(memory, old)
    ACTIONS.merge_entities(from_id: old.id, into_id: alice.id)

    old.refresh.unmerge!

    assert_equal old.id, HTM::Models::Entity.lookup(named('A. Chen'), type: :person).id
    assert_empty alice.nodes.all
    assert_equal [memory.id], old.nodes.select_map(HTM::Models::Node::ID)
  end

  def test_merge_entities_targets_the_canonical_entity
    alice = entity('Alice Chen')
    mid = entity('Alice C.')
    old = entity('A. Chen')
    mid.merge_into!(alice)

    assert_equal alice.id, ACTIONS.merge_entities(from_id: old.id, into_id: mid.id)[:into]
  end

  def test_merge_entities_refuses_meaningless_merges
    alice = entity('Alice Chen')
    old = entity('A. Chen')
    old.merge_into!(alice)

    assert_match(/already merged/, assert_raises(ArgumentError) { ACTIONS.merge_entities(from_id: old.id, into_id: alice.id) }.message)
    assert_match(/itself/, assert_raises(ArgumentError) { ACTIONS.merge_entities(from_id: alice.id, into_id: alice.id) }.message)
    assert_match(/itself/, assert_raises(ArgumentError) { ACTIONS.merge_entities(from_id: alice.id, into_id: old.id) }.message)
    assert_match(/no entity 0/, assert_raises(ArgumentError) { ACTIONS.merge_entities(from_id: 0, into_id: alice.id) }.message)
  end

  # alias_entity

  def test_alias_entity_records_another_spelling
    alice = entity('Alice Chen')

    result = ACTIONS.alias_entity(entity_id: alice.id, alias_text: "  #{named('Dr.  Chen')} ")

    assert_equal({ entity: alice.id, aliases: [named('Dr. Chen')] }, result)
    assert_equal result, ACTIONS.alias_entity(entity_id: alice.id, alias_text: named('dr. chen'))
    assert_equal alice.id, HTM::Models::Entity.lookup(named('Dr. Chen'), type: :person).id
  end

  def test_alias_entity_goes_to_the_canonical_entity
    alice = entity('Alice Chen')
    old = entity('A. Chen')
    old.merge_into!(alice)

    assert_equal alice.id, ACTIONS.alias_entity(entity_id: old.id, alias_text: named('Ally'))[:entity]
  end

  def test_alias_entity_refuses_a_spelling_another_entity_goes_by
    alice = entity('Alice Chen')
    adam = entity('Adam Chen')
    adam.add_alias(named('Dr. Chen'))

    assert_match(/already names entity #{adam.id}/,
                 assert_raises(ArgumentError) { ACTIONS.alias_entity(entity_id: alice.id, alias_text: named('Dr. Chen')) }.message)
    assert_raises(ArgumentError) { ACTIONS.alias_entity(entity_id: alice.id, alias_text: adam.name) }
  end

  def test_alias_entity_allows_a_name_merged_into_the_entity_and_other_types
    alice = entity('Alice Chen')
    old = entity('A. Chen')
    old.merge_into!(alice)
    entity('Chen', type: 'organization')

    assert_includes ACTIONS.alias_entity(entity_id: alice.id, alias_text: old.name)[:aliases], old.name
    assert_includes ACTIONS.alias_entity(entity_id: alice.id, alias_text: named('Chen'))[:aliases], named('Chen')
  end

  def test_alias_entity_refuses_a_blank_and_the_name_of_the_entity
    alice = entity('Alice Chen')

    assert_raises(ArgumentError) { ACTIONS.alias_entity(entity_id: alice.id, alias_text: '  ') }
    assert_raises(ArgumentError) { ACTIONS.alias_entity(entity_id: alice.id, alias_text: alice.name.upcase) }
  end

  # keep separate and stamps

  def test_keep_entities_separate_stamps_the_pair_on_the_lower_id
    alice = entity('Alice Chen')
    adam = entity('Adam Chen')

    result = ACTIONS.keep_entities_separate(entity_ids: [adam.id, alice.id])

    assert_equal({ separate: [alice.id, adam.id] }, result)
    assert reviewed?([alice.id, adam.id])
    assert reviewed?([adam.id, alice.id])
    refute reviewed?([alice.id, adam.id], 'someone_else')
  end

  def test_stamps_accumulate_and_leave_updated_at_alone
    alice = entity('Alice Chen')
    adam = entity('Adam Chen')
    alan = entity('Alan Chen')
    alice.update(metadata: Sequel.pg_jsonb('note' => 'kept'))
    before = alice.refresh.updated_at

    ACTIONS::EntityPair.of([alice.id, adam.id]).stamp
    ACTIONS::EntityPair.of([alan.id, alice.id]).stamp

    assert reviewed?([alice.id, adam.id])
    assert reviewed?([alice.id, alan.id])
    refute reviewed?([adam.id, alan.id])
    assert_equal before, alice.refresh.updated_at
    assert_equal 'kept', HTM.db[:entities].where(id: alice.id).get(Sequel.lit("metadata->>'note'"))
  end

  def test_a_pair_is_two_different_entities
    alice = entity('Alice Chen')

    assert_raises(ArgumentError) { ACTIONS.keep_entities_separate(entity_ids: [alice.id, alice.id]) }
    assert_raises(ArgumentError) { ACTIONS.keep_entities_separate(entity_ids: [alice.id, 0]) }
    assert_raises(ArgumentError) { ACTIONS::EntityPair.of([alice.id]).stamp }
    assert_equal [3, 7], ACTIONS::EntityPair.of(['7', 3]).ids
  end

  # tools

  def test_the_tools_record_decisions_and_report_refusals
    alice = entity('Alice Chen')
    old = entity('A. Chen')
    team  = HTM::Robots::Teams::EntityCurator.new(settings: HTM::Robots.settings)
    tools = HTM::Robots::Tools

    separate = tools::KeepEntitiesSeparate.new(team).execute(entity_ids: "#{alice.id}, #{old.id}", reason: 'different people')
    tools::AliasEntity.new(team).execute(entity_id: alice.id, alias_text: named('Ally'))
    tools::MergeEntities.new(team).execute(from_id: old.id, into_id: alice.id)
    refused = tools::MergeEntities.new(team).execute(from_id: old.id, into_id: alice.id)

    assert_equal 'different people', separate[:reason]
    assert_equal(%i[keep_entities_separate alias_entity merge_entities], team.decisions.map { it[:decision] })
    assert_match(/already merged/, refused[:error])
    assert reviewed?([alice.id, old.id])
  end

  def test_keep_entities_separate_refuses_a_pair_already_merged
    alice = entity('Alice Chen')
    old = entity('A. Chen')
    ACTIONS.merge_entities(from_id: old.id, into_id: alice.id)

    error = assert_raises(ArgumentError) { ACTIONS.keep_entities_separate(entity_ids: [old.id, alice.id]) }

    assert_match(/already merged/, error.message)
    refute reviewed?([alice.id, old.id])
  end

  # Exact names (no test marker, which would hide the legal form), so the
  # rows live only inside a rolled-back transaction
  def test_the_curator_robot_cannot_join_two_legal_forms
    HTM.db.transaction(rollback: :always) do
      acme, inc, ltd = ['Acme', 'Acme Inc', 'Acme Ltd'].map { HTM::Models::Entity.create(name: it, entity_type: 'organization') }
      ACTIONS.merge_entities(from_id: inc.id, into_id: acme.id)
      team = HTM::Robots::Teams::EntityCurator.new(settings: HTM::Robots.settings)

      reply = HTM::Robots::Tools::MergeEntities.new(team).execute(from_id: acme.id, into_id: ltd.id)

      assert_match(/different entities/, reply[:error])
      refute_predicate acme.refresh, :merged?
    end
  end

  def test_merge_entities_refuses_entities_of_two_types
    person = entity('Mercury')
    planet = entity('Mercury', type: 'location')

    error = assert_raises(ArgumentError) { ACTIONS.merge_entities(from_id: person.id, into_id: planet.id) }

    assert_match(/type/, error.message)
  end

  def test_the_tools_refuse_entities_outside_the_case
    alice = entity('Alice Chen')
    old = entity('A. Chen')
    stranger = entity('Bob Ruiz')
    robot = Object.new
    team = HTM::Robots::Teams::EntityCurator.new(settings: HTM::Robots.settings, robot_factory: ->(_) { robot })
    tools = HTM::Robots::Tools
    replies = []
    robot.define_singleton_method(:run) do |_brief, **|
      replies << tools::MergeEntities.new(team).execute(from_id: stranger.id, into_id: alice.id)
      replies << tools::AliasEntity.new(team).execute(entity_id: stranger.id, alias_text: 'Bobby')
      replies << tools::KeepEntitiesSeparate.new(team).execute(entity_ids: "#{alice.id},#{stranger.id}", reason: 'x')
      replies << tools::MergeEntities.new(team).execute(from_id: old.id, into_id: alice.id)
    end
    pair = { a: alice.id, b: old.id, a_name: alice.name, b_name: old.name, type: 'person', similarity: 0.5, contained: true }

    team.stub(:pending, [pair]) { team.work_once(limit: 1) }

    assert_equal([true, true, true, false], replies.map { it.key?(:error) })
    assert_match(/not part of this case/, replies.first[:error])
    refute_predicate stranger.refresh, :merged?
    assert_empty stranger.aliases
    assert_equal alice.id, old.refresh.merged_into_id
    assert_nil team.current_case
  end

  private

  def reviewed?(ids, team = 'entity_curator') = ACTIONS::EntityPair.of(ids).reviewed?(team)
end
