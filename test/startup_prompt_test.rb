# frozen_string_literal: true

require_relative "test_helper"

# HTM::StartupPrompt: the system prompt for a robot that uses HTM (issue #12)
class StartupPromptTest < Minitest::Test
  def render(**) = HTM::StartupPrompt.render(**)

  def test_names_the_robot_and_the_user
    text = render(robot_name: "Ada", user: "dewayne")

    assert_includes text, "You are Ada, a robot with a long-term memory called HTM."
    assert_includes text, "You are working with dewayne, a person, not a robot."
  end

  def test_without_a_user_leaves_the_user_sentence_out
    refute_includes render(robot_name: "Ada", user: nil), "You are working with"
    refute_includes render(robot_name: "Ada", user: " "), "You are working with"
  end

  def test_without_a_robot_name_uses_the_default
    assert_includes render(robot_name: nil, user: nil), "You are the robot,"
    assert_includes render(robot_name: "", user: nil), "You are the robot,"
  end

  def test_tells_the_robot_to_recall_before_saying_it_does_not_know
    text = render(user: nil)

    assert_includes text, "recall it from long-term memory before"
    assert_includes text, "remember it in long-term memory"
  end

  def test_mcp_guidance_only_when_asked
    refute_includes render(user: nil), "RecallTool"

    text = render(user: nil, channel: :mcp)
    %w[SetRobotTool GetWorkingMemoryTool RecallTool RememberTool].each { assert_includes text, it }
  end

  def test_unknown_channel_raises
    assert_raises(KeyError) { render(user: nil, channel: :smoke_signals) }
  end

  def test_mcp_guidance_names_tools_that_exist
    require_relative "../lib/htm/mcp/tools"
    named = HTM::StartupPrompt::MCP_TOOLS.scan(/\b([A-Z]\w+Tool)\b/).flatten
    defined = HTM::MCP::TOOLS.map { it.name.split('::').last }

    assert_empty named - defined
  end

  def test_htm_startup_prompt_delegates
    assert_equal render(robot_name: "Ada", user: "u", channel: :mcp),
                 HTM.startup_prompt(robot_name: "Ada", user: "u", channel: :mcp)
  end
end
