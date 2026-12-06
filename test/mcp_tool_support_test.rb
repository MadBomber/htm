# frozen_string_literal: true

require "test_helper"
require "fast_mcp"
require "htm/mcp/server"

# HTM::MCP::ToolSupport: the helpers the MCP tools share, without a database
class MCPToolSupportTest < Minitest::Test
  # Exposes ToolSupport's private helpers
  class Host
    include HTM::MCP::ToolSupport

    public(*HTM::MCP::ToolSupport.private_instance_methods)
  end

  FakeHTM  = Struct.new(:robot_id, :robot_name)
  FakeTag  = Struct.new(:name)
  FakeNode = Struct.new(:id, :content, :tags, :created_at, :occurred_at)

  def setup
    @host = Host.new
    @node = FakeNode.new(7, "x" * 300, [FakeTag.new("a:b"), FakeTag.new("c")], Time.utc(2026, 1, 2, 3, 4, 5),
                         Time.utc(2025, 6, 1))
  end

  def teardown
    HTM::MCP::GroupSession.groups.delete("support-test")
  end

  def test_failure_is_a_json_error
    assert_equal({ "success" => false, "error" => "nope" }, JSON.parse(@host.failure("nope")))
  end

  def test_robot_identity_names_the_robot
    assert_equal({ robot_id: 3, robot_name: "r" }, @host.robot_identity(FakeHTM.new(3, "r")))
  end

  def test_tag_names
    assert_equal %w[a:b c], @host.tag_names(@node)
  end

  def test_node_summary_keeps_full_content_by_default
    summary = @host.node_summary_with(@node, [{ name: "Alice Chen", type: "person" }])

    assert_equal 300, summary[:content].length
    assert_equal %w[a:b c], summary[:tags]
    assert_equal [{ name: "Alice Chen", type: "person" }], summary[:entities]
    assert_equal "2026-01-02T03:04:05Z", summary[:created_at]
    assert_equal "2025-06-01T00:00:00Z", summary[:occurred_at]
  end

  def test_node_summary_truncates_content
    assert_equal 201, @host.node_summary_with(@node, [], content_limit: 200)[:content].length
  end

  def test_with_group_yields_a_known_group
    group = Object.new
    HTM::MCP::GroupSession.set_group("support-test", group)

    assert_equal :yielded, @host.with_group("support-test") { |found| found.equal?(group) ? :yielded : :wrong }
  end

  def test_with_group_reports_an_unknown_group
    result = JSON.parse(@host.with_group("no-such-group") { flunk "should not yield" })

    assert_equal "Group 'no-such-group' not found in this session", result["error"]
  end

  def test_create_group_puts_the_robot_under_its_role
    tool = HTM::MCP::CreateGroupTool.new

    assert_equal({ active: ["r"], passive: [] }, tool.send(:initial_members, "r", "active"))
    assert_equal({ active: [], passive: ["r"] }, tool.send(:initial_members, "r", "passive"))
    assert_equal({ active: [], passive: [] }, tool.send(:initial_members, "r", "observer"))
  end

  def test_find_by_topic_treats_omitted_flags_as_false
    ltm = Minitest::Mock.new
    ltm.expect(:nodes_by_topic, [], ["db"], fuzzy: false, exact: true, min_similarity: 0.3, limit: 20)
    htm = Struct.new(:long_term_memory).new(ltm)

    result = HTM::MCP::Session.stub(:htm_instance, htm) do
      JSON.parse(HTM::MCP::FindByTopicTool.new.call(topic: "db", exact: true))
    end

    assert_equal [false, true], result.values_at("fuzzy", "exact")
    ltm.verify
  end

  def test_tools_have_snake_case_names
    assert_equal "set_robot", HTM::MCP::SetRobotTool.tool_name
    assert_equal "get_group_working_memory", HTM::MCP::GetGroupWorkingMemoryTool.tool_name
    assert_equal HTM::MCP::ALL_TOOLS.size, HTM::MCP::ALL_TOOLS.map(&:tool_name).uniq.size
  end

  def test_timeframe_input
    assert_nil @host.timeframe_input(" ")
    assert_equal :auto, @host.timeframe_input("AUTO")
    assert_equal "last week", @host.timeframe_input("last week")

    assert_equal "2026-01-01", @host.timeframe_input("2026-01-01")
  end

  # MCP and the CLI read a date and a range as HTM#recall does
  def test_iso_dates_mean_whole_days
    day = HTM::Timeframe.normalize(@host.timeframe_input("2026-01-01"))
    assert_equal Time.new(2026, 1, 1)..Time.new(2026, 1, 1, 23, 59, 59), day

    range = HTM::Timeframe.normalize(@host.timeframe_input("2026-01-01..2026-01-31"))
    assert_equal Time.new(2026, 1, 31, 23, 59, 59), range.end
  end

  def test_only_the_exact_word_confirms
    assert_equal :confirmed, @host.htm_confirmation("confirmed")
    assert_nil @host.htm_confirmation("yes")
    assert_nil @host.htm_confirmation(nil)
  end

  def test_guarded_turns_errors_into_failures
    result = JSON.parse(@host.guarded { raise ArgumentError, "bad" })

    assert_equal({ "success" => false, "error" => "bad" }, result)
  end

  def test_robot_team_tools_reject_unknown_teams
    result = JSON.parse(HTM::MCP::RobotTeamsStatusTool.new.call(teams: ["janitor"]))

    refute result["success"]
    assert_match(/Unknown team\(s\): janitor/, result["error"])
  end
end
