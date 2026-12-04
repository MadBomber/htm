# frozen_string_literal: true

require "test_helper"
require "fast_mcp"
require "htm/mcp/tools"
require "htm/mcp/group_tools"
require "htm/mcp/resources"

# HTM::MCP::ToolSupport: the helpers the MCP tools share, without a database
class MCPToolSupportTest < Minitest::Test
  # Exposes ToolSupport's private helpers
  class Host
    include HTM::MCP::ToolSupport

    public(*HTM::MCP::ToolSupport.private_instance_methods)
  end

  FakeHTM  = Struct.new(:robot_id, :robot_name)
  FakeTag  = Struct.new(:name)
  FakeNode = Struct.new(:id, :content, :tags, :created_at)

  def setup
    @host = Host.new
    @node = FakeNode.new(7, "x" * 300, [FakeTag.new("a:b"), FakeTag.new("c")], Time.utc(2026, 1, 2, 3, 4, 5))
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
    summary = @host.node_summary(@node)

    assert_equal 300, summary[:content].length
    assert_equal %w[a:b c], summary[:tags]
    assert_equal "2026-01-02T03:04:05Z", summary[:created_at]
  end

  def test_node_summary_truncates_content
    assert_equal 201, @host.node_summary(@node, content_limit: 200)[:content].length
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
end
