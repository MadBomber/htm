# frozen_string_literal: true

require_relative '../test_helper'

# Robot teams, settings, tools and the supervisor, without an LLM or database
class RobotsTeamsTest < Minitest::Test
  # Stands in for a team in supervisor tests
  class FakeTeam
    attr_reader :slug, :calls

    def initialize(slug, results)
      @slug    = slug
      @results = results
      @calls   = 0
    end

    def work_once
      @calls += 1
      result = @results.shift
      raise result if result.is_a?(Exception)

      result.to_i
    end
  end

  # Records the briefs a team would send to a robot
  class FakeRobot
    attr_reader :briefs

    def initialize = @briefs = []

    def run(brief, **)
      @briefs << brief
    end
  end

  def setup
    configure_htm_with_mocks
  end

  def test_settings_fall_back_to_the_tag_provider_and_model
    settings = HTM::Robots.settings

    assert_equal HTM.config.tag_provider, settings[:provider]
    assert_equal HTM.config.tag_model, settings[:model]
    assert_equal %w[tag_curator consolidator contradiction_detector archivist entity_curator profile_keeper], settings[:teams]
    assert_in_delta 0.6, settings.dig(:entity_curator, :min_similarity)
    assert_in_delta 0.08, settings.dig(:consolidator, :max_distance)
  end

  def test_unknown_team_is_an_error
    assert_raises(ArgumentError) { HTM::Robots.teams(%w[janitor]) }
  end

  def test_tool_ids_accept_commas_and_spaces
    assert_equal [1, 2, 3], HTM::Robots::Tools.ids('1, 2 3')
    assert_equal [4], HTM::Robots::Tools.ids([4])
  end

  def test_tool_reports_refused_actions_to_the_model
    team = HTM::Robots::Teams::Consolidator.new(settings: HTM::Robots.settings)
    tool = HTM::Robots::Tools::MergeNodes.new(team)

    result = tool.execute(keep_id: 1, drop_ids: '1')

    assert_match(/at least one node/, result[:error])
    assert_empty team.decisions
  end

  def test_pass_tool_records_a_decision
    team = HTM::Robots::Teams::Consolidator.new(settings: HTM::Robots.settings)

    HTM::Robots::Tools::Pass.new(team).execute(reason: 'fine')

    assert_equal :pass, team.decisions.last[:decision]
  end

  def test_a_decision_ends_the_robots_turn
    team = HTM::Robots::Teams::Consolidator.new(settings: HTM::Robots.settings)

    result = HTM::Robots::Tools::Pass.new(team).call(reason: 'fine')

    assert_kind_of RubyLLM::Tool::Halt, result
    assert_equal :pass, team.decisions.last[:decision]
  end

  def test_a_refused_action_lets_the_robot_choose_again
    team = HTM::Robots::Teams::Consolidator.new(settings: HTM::Robots.settings)

    result = HTM::Robots::Tools::MergeNodes.new(team).call(keep_id: 1, drop_ids: '1')

    refute_kind_of RubyLLM::Tool::Halt, result
    assert_match(/at least one node/, result[:error])
  end

  def test_a_failing_robot_leaves_its_case_for_next_cycle_and_the_batch_goes_on
    failing = Object.new
    failing.define_singleton_method(:run) { |*, **| raise RobotLab::ToolLoopError, 'too many tool calls' }
    team = HTM::Robots::Teams::Consolidator.new(settings: HTM::Robots.settings, robot_factory: ->(_) { failing })
    reviewed = []

    team.stub(:pending, %i[first second]) do
      team.stub(:needs_robot?, true) do
        team.stub(:brief, 'case') do
          team.stub(:mark_reviewed, ->(c) { reviewed << c }) { assert_equal 2, team.work_once(limit: 2) }
        end
      end
    end

    assert_empty reviewed
  end

  def test_consolidator_sends_only_close_pairs_to_a_robot
    team = HTM::Robots::Teams::Consolidator.new(settings: HTM::Robots.settings)

    HTM::Robots::EntityAgreement.stub(:nodes_disagree?, false) do
      assert team.needs_robot?(other_id: 2, distance: 0.05)
      refute team.needs_robot?(other_id: 2, distance: 0.2)
      refute team.needs_robot?(other_id: nil, distance: nil)
    end
  end

  def test_consolidator_clears_a_close_pair_whose_entities_disagree
    team = HTM::Robots::Teams::Consolidator.new(settings: HTM::Robots.settings)

    HTM::Robots::EntityAgreement.stub(:nodes_disagree?, true) do
      refute team.needs_robot?(node_id: 1, other_id: 2, distance: 0.05)
    end
  end

  def test_a_team_settles_nothing_by_default
    team = HTM::Robots::Teams::Consolidator.new(settings: HTM::Robots.settings)

    assert_nil team.send(:settle, { node_id: 1 })
  end

  def test_the_entity_curator_and_profile_keeper_are_known_teams
    assert_equal HTM::Robots::Teams::EntityCurator, HTM::Robots.team_class('entity_curator')
    assert_equal HTM::Robots::Teams::ProfileKeeper, HTM::Robots.team_class('profile_keeper')
    assert_equal %w[tag_curator consolidator contradiction_detector archivist entity_curator profile_keeper], HTM::Robots.team_classes.keys
  end

  def test_tag_curator_hands_each_pair_to_a_fresh_robot_once
    robot = FakeRobot.new
    team  = HTM::Robots::Teams::TagCurator.new(settings: HTM::Robots.settings, robot_factory: ->(_) { robot })
    pair  = { a: 'ai:llms', b: 'ai:llm' }

    team.stub(:pending, [pair]) do
      team.stub(:tag_line, ->(name) { "- #{name}" }) { team.work_once(limit: 1) }
    end

    assert_equal 1, robot.briefs.size
    assert_match(/ai:llms/, robot.briefs.first)
    assert_equal 'ai:llm|ai:llms', HTM::Robots::Teams::TagCurator.pair_key(pair)
  end

  def test_archivist_groups_nodes_under_their_deepest_tag
    rows = [
      { node_id: 1, tag: 'a' }, { node_id: 1, tag: 'a:b' },
      { node_id: 2, tag: 'a' }, { node_id: 2, tag: 'a:b' },
      { node_id: 3, tag: 'a' }
    ]

    groups = HTM::Robots::Teams::Archivist.group_by_deepest_tag(rows, max_group: 10)

    assert_equal [{ tag: 'a:b', node_ids: [1, 2] }, { tag: 'a', node_ids: [3] }], groups
  end

  def test_archivist_waits_for_a_full_group
    team = HTM::Robots::Teams::Archivist.new(settings: HTM::Robots.settings)

    refute team.needs_robot?(node_ids: [1, 2])
    assert team.needs_robot?(node_ids: [1, 2, 3])
  end

  def test_supervisor_idles_only_after_an_empty_cycle
    sleeps = []
    team   = FakeTeam.new('t', [2, 0, 0])
    sup    = HTM::Robots::Supervisor.new(teams: [team], idle_seconds: 7, sleeper: ->(s) { sleeps << s })

    sup.run(max_cycles: 3)

    assert_equal 3, team.calls
    assert_equal [7.0, 7.0], sleeps
  end

  def test_supervisor_benches_a_failing_team_and_keeps_the_others_working
    bad  = FakeTeam.new('bad', [RuntimeError.new('boom')])
    good = FakeTeam.new('good', [1, 1])
    sup  = HTM::Robots::Supervisor.new(teams: [bad, good], idle_seconds: 60, sleeper: ->(_) {})

    sup.run(max_cycles: 2)

    assert_equal 1, bad.calls
    assert_equal 2, good.calls
  end

  def test_run_until_stops_the_supervisor_when_asked
    team = FakeTeam.new('idle', [])
    sup  = HTM::Robots::Supervisor.new(teams: [team], idle_seconds: 30)
    polls = 0

    HTM::Robots.stub(:supervisor, sup) do
      HTM::Robots.run_until(-> { (polls += 1) > 2 }, poll: 0.01)
    end

    refute sup.running?
    assert_operator team.calls, :>=, 1
  end

  def test_status_counts_pending_cases_per_team
    team = HTM::Robots::Teams::Archivist.new(settings: HTM::Robots.settings)

    team.stub(:pending, [1, 2]) do
      HTM::Robots.stub(:teams, [team]) do
        assert_equal({ 'archivist' => 2 }, HTM::Robots.status)
      end
    end
  end

  def test_supervisor_thread_stops_promptly
    team = FakeTeam.new('idle', [])
    sup  = HTM::Robots::Supervisor.new(teams: [team], idle_seconds: 30)

    sup.start
    sleep 0.05
    started = Time.now
    sup.stop

    refute sup.running?
    assert_operator Time.now - started, :<, 2
  end

  def test_teams_default_to_the_configured_ones
    settings = HTM::Robots.settings.merge(teams: %w[archivist])

    assert_equal %w[archivist], HTM::Robots.teams(nil, settings:).map(&:slug)
    assert_equal %w[archivist], HTM::Robots.teams([], settings:).map(&:slug)
    assert_equal %w[consolidator], HTM::Robots.teams(%w[consolidator], settings:).map(&:slug)
  end

  def test_team_class_names_the_known_teams_for_an_unknown_one
    error = assert_raises(ArgumentError) { HTM::Robots.team_class("janitor") }

    assert_match(/have: tag_curator, consolidator/, error.message)
    assert_equal HTM::Robots::Teams::Archivist, HTM::Robots.team_class(:archivist)
  end

  def test_deep_symbolize_nested_hashes
    assert_equal({ a: { b: 1 } }, HTM::Robots.deep_symbolize({ "a" => { "b" => 1 } }))
  end

  def test_archivist_deepest_tag_prefers_depth_then_name
    rows = [{ tag: "a" }, { tag: "a:b" }, { tag: "a:c" }]

    assert_equal "a:c", HTM::Robots::Teams::Archivist.deepest_tag(rows)
  end

  def test_contradiction_band_lies_between_duplicate_and_unrelated
    team = HTM::Robots::Teams::ContradictionDetector.new(
      settings: { consolidator: { max_distance: 0.1 }, contradiction_detector: { max_distance: 0.3 } }
    )

    refute team.send(:in_band?, { distance: 0.05 })
    assert team.send(:in_band?, { distance: 0.2 })
    refute team.send(:in_band?, { distance: 0.4 })
    assert team.needs_robot?(others: [2])
    refute team.needs_robot?(others: [])
  end

  def test_team_system_prompt_comes_from_the_class
    team = HTM::Robots::Teams::Consolidator.new(settings: HTM::Robots.settings)

    assert_equal HTM::Robots::Teams::Consolidator::SYSTEM_PROMPT, team.system_prompt
  end

  def test_roster_benches_a_raising_team_until_its_time_is_up
    roster = HTM::Robots::Supervisor::Roster.new([FakeTeam.new("bad", [RuntimeError.new("boom")])], 60)

    assert_equal 0, roster.work
    assert roster.benched?("bad")
    refute roster.benched?("other")
  end

  def test_roster_releases_a_team_after_the_bench_period
    roster = HTM::Robots::Supervisor::Roster.new([FakeTeam.new("bad", [RuntimeError.new("boom"), 3])], 0)

    roster.work

    refute roster.benched?("bad")
    assert_equal 3, roster.work
  end

  def test_idler_skips_the_wait_once_stopped
    waits = []
    idler = HTM::Robots::Supervisor::Idler.new(5.0, sleeper: ->(seconds) { waits << seconds })

    idler.idle
    idler.stop!
    idler.idle

    assert idler.stopped?
    assert_equal [5.0], waits
    idler.resume
    refute idler.stopped?
  end

  def test_idler_stop_cuts_a_real_wait_short
    idler   = HTM::Robots::Supervisor::Idler.new(30.0)
    started = Time.now
    Thread.new do
      sleep 0.05
      idler.stop!
    end

    idler.idle

    assert_operator Time.now - started, :<, 2
  end
end
