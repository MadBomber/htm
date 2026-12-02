# frozen_string_literal: true

require "test_helper"
require "htm/mcp/cli"
require "htm/admin"

# `htm_mcp tasks ...` runs HTM's asgard tasks without a .loki file.
class MCPCLITasksTest < Minitest::Test
  def test_tasks_is_a_command
    assert HTM::MCP::CLI.command?("tasks")
    refute HTM::MCP::CLI.command?("rake")
  end

  def test_load_htm_tasks_registers_the_groups
    tasks = HTM::MCP::CLI.load_htm_tasks

    %w[db enrich files tags].each { assert_includes tasks.subcommands, it }
  end

  def test_no_arguments_lists_the_tasks
    out, = capture_io { HTM::MCP::CLI.run(["tasks"]) }

    %w[db enrich files tags].each { assert_match(/\b#{it} SUBCOMMAND/, out) }
  end

  def test_a_group_lists_its_tasks
    out, = capture_io { HTM::MCP::CLI.run(%w[tasks tags help]) }

    assert_includes out, "tags tree [PREFIX]"
  end

  def test_arguments_reach_the_task
    received = nil
    HTM::MCP::CLI.load_htm_tasks
    HTM::Admin::TagCommands.stub(:tree, ->(prefix) { received = prefix }) do
      HTM::MCP::CLI.run(%w[tasks tags tree database])
    end

    assert_equal "database", received
  end

  def test_unknown_task_exits_non_zero
    _out, err = capture_io do
      error = assert_raises(SystemExit) { HTM::MCP::CLI.run(%w[tasks db no_such_task]) }
      refute_predicate error, :success?
    end

    assert_includes err, "no_such_task"
  end

  def test_help_documents_tasks_not_rake
    out, = capture_io { HTM::MCP::CLI.print_help }

    assert_includes out, "htm_mcp tasks db stats"
    refute_match(/\brake\b/, out)
  end
end
