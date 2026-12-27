# frozen_string_literal: true

require_relative 'test_helper'
require 'securerandom'
require_relative '../bin/console_helpers'

# The commands of the development console (bin/console, .irbrc). Each one
# is called here, so a model or API change that breaks one fails a test
# instead of surprising whoever opens the console next.
class ConsoleHelpersTest < Minitest::Test
  include ConsoleHelpers
  include ExactNeighbors

  def setup
    skip_without_database
    configure_htm_with_mocks
    ConsoleHelpers.define_model_shortcuts!
    @key = "console#{SecureRandom.hex(6)}"
    @robot = Robot.create(name: "#{@key} robot")
    @node = Node.create(content: "A #{@key} memory about pgvector\nwith a second line", token_count: 9)
    @other = Node.create(content: "Another #{@key} memory", token_count: 4)
    [@node, @other].each { RobotNode.create(robot_id: @robot.id, node_id: it.id) }
    @node.add_tags(["#{@key}:database:postgresql"])
  end

  def teardown
    return unless @robot

    ids = [@node.id, @other.id]
    RobotNode.dataset.unfiltered.where(node_id: ids).delete
    NodeTag.dataset.unfiltered.where(node_id: ids).delete
    Node.dataset.unfiltered.where(id: ids).delete
    Tag.dataset.unfiltered.where(Sequel.like(:name, "#{@key}%")).delete
    Robot.where(id: @robot.id).delete
  end

  def test_the_instances_are_built_once_under_their_names
    assert_equal "IRB Console", htm.robot_name
    assert_same htm, htm
    assert_equal %w[User Assistant Researcher Coder], [user, assistant, researcher, coder].map(&:robot_name)
  end

  def test_db_stats_counts_every_table
    out = printed { db_stats }

    assert_match(/Nodes:\s+\d+ \(\d+ deleted\)/, out)
    %w[Tags NodeTags Robots RobotNodes FileSources].each { assert_match(/#{it}:\s+\d+/, out) }
  end

  def test_recent_nodes_prints_the_newest_first
    out = printed { assert_nil recent_nodes(2) }

    assert_operator out.index("Node #{@other.id}:"), :<, out.index("Node #{@node.id}:")
    assert_includes out, "Tags: #{@key}:database:postgresql"
    assert_includes out, "Tags: (no tags)"
    assert_includes out, "Embedding: ✗"
  end

  def test_recent_by_robot_prints_that_robots_nodes
    out = printed { assert_nil recent_by_robot(@robot.name) }

    assert_includes out, "Node #{@node.id}: A #{@key} memory about pgvector with a second li..."
    assert_includes out, "Node #{@other.id}:"
    assert_equal("Robot 'nobody #{@key}' not found\n", printed { recent_by_robot("nobody #{@key}") })
  end

  def test_node_info_prints_the_node_and_returns_it
    node = nil
    out = printed { node = node_info(@node.id) }

    assert_equal @node.id, node.id
    assert_includes out, "=== Node #{@node.id} ==="
    assert_includes out, "Status: asserted (confidence unrated)"
    assert_includes out, "Tags:\n  - #{@key}:database:postgresql"
    assert_includes out, "Robots:\n  - #{@robot.name}"
    assert_includes out, "Deleted: No"
  end

  def test_node_info_finds_deleted_nodes_and_says_when_there_is_none
    @other.soft_delete!

    assert_match(/Deleted: Yes/, printed { node_info(@other.id) })
    assert_includes printed { node_info(@other.id) }, "Tags:\n  (no tags)"
    assert_equal("Node 0 not found\n", printed { assert_nil node_info(0) })
  end

  def test_nodes_in_is_a_dataset_of_nodes_stored_in_the_timeframe
    assert_equal [@node.id, @other.id].sort, nodes_in(today).where(id: [@node.id, @other.id]).select_order_map(:id)
    assert_empty nodes_in(yesterday).where(id: @node.id).all
  end

  def test_tag_tree_prints_the_hierarchy_under_a_prefix
    out = printed { assert_nil tag_tree(@key) }

    assert_includes out, @key
    assert_includes out, "postgresql"
    assert_includes printed { tag_tree }, "postgresql"
  end

  def test_the_tag_lists_count_nodes
    line = "#{@key}:database:postgresql (1 nodes)"

    assert_includes printed { assert_nil recent_tags(1) }, line
    assert_includes printed { assert_nil search_tags("#{@key.upcase}:data") }, line
    assert_match(/\A\n=== Popular Tags ===\n(.+ \(\d+ nodes\)\n)+\z/, printed { assert_nil popular_tags(3) })
  end

  def test_search_tags_takes_the_pattern_literally
    assert_equal("\n=== Tags matching '#{@key}%_x' ===\n", printed { search_tags("#{@key}%_x") })
  end

  def test_list_robots_counts_each_robots_nodes
    assert_match(/^#{@robot.name} \(2 nodes\) - created /, printed { assert_nil list_robots })
  end

  def test_remember_stores_as_the_console_robot_and_returns_the_node
    node = nil
    out = printed { node = remember("#{@key} remembered", tags: ["#{@key}:remembered"], metadata: { source: "test" }) }

    assert_equal "✓ Created node #{node.id}\n", out
    assert_equal "#{@key} remembered", node.content
    assert_equal ["#{@key}:remembered"], node.tag_names
    assert_equal "test", node.metadata["source"]
  ensure
    forget_remembered(node)
  end

  def test_recall_and_search_find_the_memory
    assert_includes recall(@key, limit: 5), @node.content
    assert_includes recall(@key, raw: true).map { it["id"] }, @node.id
    assert_includes search(@key, strategy: :fulltext, limit: 5).map { it["id"] }, @other.id
  end

  def test_similar_to_lists_the_nearest_nodes
    [[@node, [0.1, 0.2, 0.3]], [@other, [0.1, 0.2, 0.4]]].each do |node, vector|
      node.update(embedding: HTM::SqlBuilder.sanitize_embedding(vector), embedding_dimension: 3)
    end

    assert_includes similar_to(@node.id, limit: 1000).map(&:id), @other.id
  end

  def test_popular_tags_come_with_their_counts
    tag = HTM::Models::Tag.popular_tags(100_000).find { it.name == "#{@key}:database:postgresql" }

    assert_equal 1, tag[:usage_count]
  end

  def test_similar_to_is_empty_without_an_embedding
    assert_empty similar_to(@node.id)
    assert_raises(Sequel::NoMatchingRow) { similar_to(0) }
  end

  def test_the_timeframes_are_ranges_of_time
    now = Time.now

    assert_operator today.begin, :<=, now
    assert_operator yesterday.end, :<, today.begin
    assert_operator this_week.begin, :<=, today.begin
    assert_operator last_week.end, :<, this_week.begin
    assert_in_delta 7 * 86_400, last_week.end - last_week.begin, 3700
  end

  def test_loaded_files_lists_each_source
    source = FileSource.create(file_path: "/tmp/#{@key}.md", file_hash: @key, mtime: Time.now, last_synced_at: Time.now)

    assert_match(%r{^/tmp/#{@key}\.md \(0 chunks, }, printed { assert_nil loaded_files })
  ensure
    source&.delete
  end

  def test_reload_forgets_the_instances
    first = htm
    printed { reload! }

    refute_same first, htm
  end

  def test_htm_help_names_every_command
    help = printed { assert_nil htm_help }
    quiet = %i[preview embedding_mark tag_line node_summary node_details bullets]

    (ConsoleHelpers.instance_methods(false) - quiet).each { assert_match(/\b#{Regexp.escape(it.to_s)}/, help, "#{it} is not in htm_help") }
  end

  def test_preview_is_one_short_line
    assert_equal "a b c", preview("a\n  b\tc ")
    assert_equal "#{'x' * 60}...", preview("x" * 61)
    assert_equal "x" * 60, preview("x" * 60)
    assert_equal "", preview(nil)
  end

  def test_embedding_mark_gives_the_dimensions
    @node.update(embedding: HTM::SqlBuilder.sanitize_embedding([0.1, 0.2, 0.3]), embedding_dimension: 3)

    assert_equal "✓ (3d)", embedding_mark(@node.refresh)
    assert_equal "✗", embedding_mark(@other)
  end

  def test_bullets_lists_names_or_says_there_are_none
    assert_equal "  - a\n  - b", bullets(%w[a b], "tags")
    assert_equal "  (no robots)", bullets([], "robots")
  end

  def test_the_model_shortcuts_are_the_models
    assert_equal ConsoleHelpers::MODELS, ConsoleHelpers.define_model_shortcuts!
    ConsoleHelpers::MODELS.each { assert_same HTM::Models.const_get(it), ConsoleHelpers.const_get(it) }
  end

  private

  def printed(&) = capture_io(&).first

  def forget_remembered(node)
    return unless node

    [RobotNode, NodeTag].each { it.dataset.unfiltered.where(node_id: node.id).delete }
    Node.dataset.unfiltered.where(id: node.id).delete
  end
end
