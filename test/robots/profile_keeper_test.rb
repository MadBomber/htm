# frozen_string_literal: true

require_relative '../test_helper'
require_relative '../entity_test_support'
require 'minitest/mock'

# HTM::Robots::Teams::ProfileKeeper: its cases, its brief, its tools and
# the actions behind them
class RobotsProfileKeeperTest < Minitest::Test
  include EntityTestSupport

  # Records the briefs a team sends and, when told to, acts like a robot
  # that calls one of the team's tools
  class FakeRobot
    attr_reader :briefs
    attr_accessor :team, :act

    def initialize = @briefs = []

    def run(brief, **)
      @briefs << brief
      act&.call(team)
    end
  end

  def setup
    super
    @htm = HTM.new(robot_name: "profile-keeper-#{@marker}")
    @robot = FakeRobot.new
    @maria = entity('Maria Okafor')
    @before = node('Maria Okafor is a structural engineer')
    @entry = HTM::Profile::Writer.add(@maria, kind: :identity, content: 'Maria Okafor is a structural engineer',
                                              sources: [@before.id])
    mention(@before, @maria)
  end

  def teardown
    HTM::Models::Robot.where(name: "profile-keeper-#{@marker}").delete if database_available? && @marker
    super
  end

  # cases

  def test_a_new_memory_about_an_entity_with_a_profile_is_a_case
    memory = mentioning('Maria Okafor moved to Abuja')

    assert_equal [{ node_id: memory.id, entity_id: @maria.id }], pending
  end

  def test_what_is_not_a_case
    old = node('Maria Okafor likes jazz', created_at: Time.now - 3600)
    mention(old, @maria)
    mentioning('Maria Okafor may be moving', epistemic_status: 'inferred')
    mentioning('Maria Okafor might retire', epistemic_status: 'hypothesis')
    mentioning('Maria Okafor visited Kano').soft_delete!
    HTM::Robots::Actions::ProfileCase.new(node_id: mentioning('Maria Okafor ate lunch').id, entity_id: @maria.id).stamp
    cited = mentioning('Maria Okafor is a bridge engineer')
    HTM::Profile::Writer.edit(@entry.id, sources: [@before.id, cited.id])
    mention(node('Bob Ruiz moved to Abuja'), entity('Bob Ruiz'))

    assert_empty pending
  end

  def test_a_reviewed_memory_comes_back_when_it_changes
    memory = mentioning('Maria Okafor moved to Abuja')
    HTM::Robots::Actions::ProfileCase.new(node_id: memory.id, entity_id: @maria.id).stamp

    assert HTM::Robots::Actions::ProfileCase.new(node_id: memory.id, entity_id: @maria.id).reviewed?
    refute HTM::Robots::Actions::ProfileCase.new(node_id: memory.id, entity_id: @maria.id).reviewed?('someone_else')

    memory.update(content: "#{memory.content} in May")

    assert_equal([memory.id], pending.map { it[:node_id] })
  end

  def test_a_mention_of_a_merged_entity_is_a_case_of_the_canonical_one
    duplicate = entity('M. Okafor')
    duplicate.merge_into!(@maria)
    memory = node('M. Okafor moved to Abuja')
    mention(memory, duplicate)

    assert_equal [{ node_id: memory.id, entity_id: @maria.id }], pending
  end

  # brief

  def test_the_brief_shows_the_memory_and_the_profile
    memory = mentioning('Maria Okafor moved to Abuja')

    text = keeper.brief(node_id: memory.id, entity_id: @maria.id)

    assert_includes text, 'Does this memory call for a change to the profile below?'
    assert_includes text, memory.content
    assert_includes text, "The profile has 1 of 40 entries, each at most 200 characters.\n<material>\nProfile of #{@maria.name} (person):\n"
    assert_includes text, "- entry #{@entry.id} [IDENTITY] Maria Okafor is a structural engineer (from memory #{@before.id})"
  end

  def test_profile_brief_lines
    HTM.configure { it.profile.max_entries = 1 }
    profile = HTM::Profile.of(@maria)
    brief = HTM::Robots::ProfileBrief

    assert_match(/It is full: nothing can be added until an entry is removed\.\z/, brief.summary(profile))
    assert_equal 'no source', brief.sources([])
    assert_equal 'from memories 3, 4', brief.sources([3, 4])
    @before.soft_delete!

    assert_match(/\(from memory #{@before.id}; unsupported\)\z/, brief.entry(HTM::Profile.of(@maria).entries.first))
  end

  # tools, as the robot calls them

  def test_a_case_handled_by_a_robot_that_adds_an_entry
    memory = mentioning('Maria Okafor always wants measurements in metric units, she said')
    @robot.act = ->(team) { tool(:AddProfileEntry, team).execute(kind: 'instruction', content: 'Give measurements in metric units') }

    team = keeper
    handled = team.stub(:pending, pending) { team.work_once(limit: 10) }

    added = HTM::Profile.of(@maria).entries.last
    assert_equal 1, handled
    assert_equal ['instruction', [memory.id], @htm.robot_id], [added.kind, added.source_node_ids, added.robot_id]
    assert_equal :add_profile_entry, team.decisions.last[:decision]
    assert_empty pending
  end

  def test_edit_cites_the_memory_and_remove_is_a_soft_delete
    memory = mentioning('Maria Okafor is now a bridge engineer')
    team = in_case(memory)

    result = tool(:EditProfileEntry, team).execute(entry_id: @entry.id, content: 'Maria Okafor is a bridge engineer')

    assert_equal({ edited: @entry.id, content: 'Maria Okafor is a bridge engineer', sources: [@before.id, memory.id] }, result)
    result = tool(:RemoveProfileEntry, team).execute(entry_id: @entry.id, reason: 'she retired')

    assert_equal({ removed: @entry.id, content: 'Maria Okafor is a bridge engineer', reason: 'she retired' }, result)
    assert_equal :active, @htm.profile_restore(@entry.id)[:status]
  end

  def test_a_refused_write_comes_back_to_the_robot_as_an_error
    team = in_case(mentioning('Maria Okafor is a structural engineer, again'))

    assert_match(/already/, tool(:AddProfileEntry, team).execute(kind: 'identity', content: 'Maria Okafor is a structural engineer')[:error])
    assert_match(/unknown kind|kind/, tool(:AddProfileEntry, team).execute(kind: 'mood', content: 'Maria Okafor is happy')[:error])
    assert_match(/not part of the profile of #{@maria.name}/, tool(:RemoveProfileEntry, team).execute(entry_id: other_entry.id, reason: 'x')[:error])
    assert_match(/not part of the profile/, tool(:EditProfileEntry, team).execute(entry_id: other_entry.id, content: 'x')[:error])
    assert_empty team.decisions
  end

  def test_without_a_case_the_tools_refuse
    assert_equal({ error: 'there is no case to act on' }, tool(:AddProfileEntry, keeper).execute(kind: 'identity', content: 'x'))
  end

  def test_an_inferred_memory_cannot_be_a_source
    memory = mentioning('Maria Okafor may like jazz', epistemic_status: 'inferred')

    error = assert_raises(ArgumentError) do
      HTM::Robots::Actions.add_profile_entry(entity_id: @maria.id, node_id: memory.id, kind: 'attribute', content: 'Maria Okafor likes jazz')
    end

    assert_equal "memory #{memory.id} is inferred: a profile takes only what was stated", error.message
  end

  private

  def keeper
    HTM::Robots::Teams::ProfileKeeper.new(htm: @htm, robot_factory: lambda { |team|
      @robot.team = team
      @robot
    })
  end

  # The keeper's cases among this test's entities
  def pending
    ids = HTM::Models::Entity.with_deleted.where(Sequel.like(:name, "%#{@marker}%")).select_map(:id)
    keeper.pending(10_000).select { ids.include?(it[:entity_id]) }
  end

  def mentioning(text, **attributes)
    memory = node(text, **attributes)
    mention(memory, @maria)
    memory
  end

  def tool(name, team) = HTM::Robots::Tools.const_get(name).new(team)

  # A keeper handling the case of +memory+ and Maria
  def in_case(memory)
    team = keeper
    team.instance_variable_set(:@current_case, { node_id: memory.id, entity_id: @maria.id })
    team
  end

  def other_entry
    @other_entry ||= HTM::Profile::Writer.add(entity('Bob Ruiz'), kind: :identity, content: 'Bob Ruiz is a welder')
  end
end
