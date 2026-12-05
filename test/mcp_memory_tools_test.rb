# frozen_string_literal: true

require_relative "test_helper"
require "tmpdir"

# The MCP tools added for full HTM coverage: nodes, tags, files and groups
class MCPMemoryToolsTest < Minitest::Test
  PREFIX = "mcp_mem_test"

  def setup
    skip_without_database
    return if skipped?

    require_relative "../lib/htm/mcp/server"
    HTM::MCP::Session.attach_logger(Logger.new(IO::NULL))
    configure_htm_with_mocks
    @marker = SecureRandom.hex(6)
    use_robot("#{PREFIX}_#{@marker}")
  end

  def teardown
    return if skipped?

    HTM::MCP::GroupSession.group_names.each { HTM::MCP::GroupSession.remove_group(it) }
    HTM::Models::Node.with_deleted.where(Sequel.like(:content, "%#{@marker}%")).delete
    HTM::Models::Robot.where(Sequel.like(:name, "#{PREFIX}%")).each do |robot|
      HTM::Models::RobotNode.where(robot_id: robot.id).delete
      robot.delete
    end
  end

  def test_recall_filters_by_metadata
    remember("alpha #{@marker}", metadata: { kind: "keep" })
    remember("alpha #{@marker} other", metadata: { kind: "skip" })

    result = call(HTM::MCP::RecallTool, query: @marker, strategy: "fulltext", metadata: { "kind" => "keep" })

    assert_equal(["keep"], result["results"].map { it["metadata"]["kind"] })
  end

  def test_remember_and_recall_by_event_time
    stored = call(HTM::MCP::RememberTool, content: "launch #{@marker}", occurred_at: "2021-04-05T00:00:00Z",
                                          valid_until: "2022-01-01")

    assert_equal [Time.utc(2021, 4, 5), "stated"], [Time.parse(stored["occurred_at"]), stored["time_source"]]
    found = call(HTM::MCP::RecallTool, query: @marker, strategy: "fulltext", timeframe: "2021-04-01..2021-04-30")
    assert_equal([Time.utc(2021, 4, 5)], found["results"].map { Time.parse(it["occurred_at"]) })
    assert_empty call(HTM::MCP::RecallTool, query: @marker, strategy: "fulltext", as_of: "2023-01-01")["results"]
    assert_equal "stated", call(HTM::MCP::GetNodeTool, node_id: stored["node_id"])["node"]["time_source"]
  end

  def test_remember_rejects_a_backwards_span
    result = call(HTM::MCP::RememberTool, content: "bad #{@marker}", occurred_at: "2021-04-05", occurred_until: "2021-01-01")

    refute result["success"]
  end

  def test_permanent_forget_needs_confirmation
    node_id = remember("doomed #{@marker}")

    refute call(HTM::MCP::ForgetTool, node_id:, permanent: true)["success"]
    assert call(HTM::MCP::ForgetTool, node_id:, permanent: true, confirm: "confirmed")["success"]
    assert_nil HTM::Models::Node.with_deleted[node_id]
  end

  def test_forget_content_and_list_deleted
    ids = [remember("first #{@marker}"), remember("second #{@marker}")]

    result = call(HTM::MCP::ForgetContentTool, content: @marker)

    assert_equal ids.sort, result["node_ids"].sort
    deleted = call(HTM::MCP::ListDeletedTool, limit: 100)["nodes"].map { it["id"] }
    assert_empty ids - deleted
  end

  def test_purge_deleted_needs_confirmation
    refute call(HTM::MCP::PurgeDeletedTool, confirm: "yes")["success"]
    assert call(HTM::MCP::PurgeDeletedTool, confirm: "confirmed", older_than_days: 3650)["success"]
  end

  def test_get_node_tag_and_untag
    node_id = remember("tagged #{@marker}", metadata: { source: "test" })

    tagged = call(HTM::MCP::TagNodeTool, node_id:, tags: ["mcp:test"])
    assert_equal ["mcp", "mcp:test"], tagged["tags"]

    untagged = call(HTM::MCP::UntagNodeTool, node_id:, tag: "mcp:test")
    assert_equal ["mcp"], untagged["tags"]

    node = call(HTM::MCP::GetNodeTool, node_id:)["node"]
    assert_equal({ "source" => "test" }, node["metadata"])
    refute node.key?("embedding")
  end

  def test_get_node_reports_a_missing_node
    refute call(HTM::MCP::GetNodeTool, node_id: -1)["success"]
  end

  def test_assemble_context_and_clear_working_memory
    remember("context line #{@marker}")

    context = call(HTM::MCP::AssembleContextTool, strategy: "recent")
    assert_includes context["context"], @marker

    assert call(HTM::MCP::ClearWorkingMemoryTool)["success"]
    assert_equal 0, call(HTM::MCP::AssembleContextTool)["node_count"]
    refute call(HTM::MCP::AssembleContextTool, strategy: "important")["success"]
  end

  def test_set_robot_restores_working_memory
    remember("remembered #{@marker}")
    HTM::MCP::Session.instance_variable_set(:@htm_instance, nil)

    result = call(HTM::MCP::SetRobotTool, name: HTM::MCP::Session.robot_name)

    assert_equal 1, result["working_memory_nodes"]
  end

  def test_popular_tags_and_search_by_tags
    node_id = remember("searchable #{@marker}")
    call(HTM::MCP::TagNodeTool, node_id:, tags: ["mcpsearch:#{@marker}"])

    popular = call(HTM::MCP::PopularTagsTool, limit: 1000)["tags"].map { it["name"] }
    assert_includes popular, "mcpsearch:#{@marker}"

    found = call(HTM::MCP::SearchByTagsTool, tags: ["mcpsearch:#{@marker}"], match: "all")
    assert_equal([node_id], found["results"].map { it["id"] })

    tree = call(HTM::MCP::TagTreeTool, prefix: "mcpsearch", format: "mermaid")["tree"]
    assert_includes tree, @marker
  ensure
    HTM::Models::Tag.where(Sequel.like(:name, "mcpsearch%")).delete
  end

  def test_list_robots_includes_the_current_robot
    robots = call(HTM::MCP::ListRobotsTool, limit: 1000)["robots"].map { it["name"] }

    assert_includes robots, HTM::MCP::Session.robot_name
  end

  def test_load_inspect_and_unload_a_file
    Dir.mktmpdir do |dir|
      path = File.join(dir, "notes.md")
      File.write(path, "---\ntitle: Notes\n---\n# Notes #{@marker}\n\nSome text #{@marker}.\n")

      loaded = call(HTM::MCP::LoadFileTool, path:)
      assert_operator loaded["chunks_created"], :>, 0

      info = call(HTM::MCP::FileInfoTool, path:)
      assert_equal "Notes", info["file"]["frontmatter"]["title"]
      assert_equal "synced", info["file"]["sync_state"]

      assert_includes call(HTM::MCP::ListFilesTool)["files"].map { it["file_path"] }, File.expand_path(path)
      assert_equal loaded["chunks_created"], call(HTM::MCP::UnloadFileTool, path:)["chunks_deleted"]
      refute call(HTM::MCP::FileInfoTool, path:)["success"]
    end
  end

  def test_load_file_reports_a_missing_file
    result = call(HTM::MCP::LoadFileTool, path: "/no/such/#{@marker}.md")

    refute result["success"]
    assert_match(/File not found/, result["error"])
  end

  def test_group_clear_and_transfer_working_memory
    first = HTM::MCP::Session.robot_name
    call(HTM::MCP::CreateGroupTool, name: "g-#{@marker}")
    group = HTM::MCP::GroupSession.get_group("g-#{@marker}")
    second = "#{PREFIX}_second_#{@marker}"
    group.add_active(second)
    group.remember("shared #{@marker}", originator: first)

    transfer = call(HTM::MCP::TransferWorkingMemoryTool, group_name: "g-#{@marker}", from_robot: first,
                                                         to_robot: second, clear_source: false)
    assert transfer["success"]

    refute call(HTM::MCP::TransferWorkingMemoryTool, group_name: "g-#{@marker}", from_robot: "nobody",
                                                     to_robot: second)["success"]

    cleared = call(HTM::MCP::ClearGroupWorkingMemoryTool, group_name: "g-#{@marker}")
    assert_operator cleared["cleared"], :>, 0
  end

  def test_config_resource_has_no_credentials
    config = JSON.parse(HTM::MCP::ConfigResource.new.content)

    assert config.key?("embedding")
    refute_match(/api_key|password/i, config.to_json)
  end

  private

  def use_robot(name)
    HTM::MCP::Session.instance_variable_set(:@htm_instance, nil)
    HTM::MCP::Session.set_robot(name)
  end

  def call(tool, **) = JSON.parse(tool.new.call(**))

  def remember(content, **) = call(HTM::MCP::RememberTool, content:, **).fetch("node_id")
end
