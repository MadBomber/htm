# frozen_string_literal: true

require "test_helper"

# Nodes are linked only to their most specific tags; a tag's ancestors are
# implied by its name and matched by prefix.
class MostSpecificTagsTest < Minitest::Test
  include ExactNeighbors

  def setup
    skip_without_database

    # Reset circuit breaker
    HTM::TagService.reset_circuit_breaker!

    # Configure HTM with mocks
    configure_htm_with_mocks

    # Clean up old test tags first (before creating new HTM instance)
    cleanup_old_test_tags

    # Create HTM instance for tests
    @robot_name = "most_specific_tag_test_robot_#{Time.now.to_i}_#{rand(10_000)}"
    @htm = HTM.new(robot_name: @robot_name)
  end

  def teardown
    cleanup_current_test_data if defined?(@htm) && @htm
    reset_htm_configuration
  end

  # ==========================================================================
  # Tag.expand_hierarchy tests
  # ==========================================================================

  def test_expand_hierarchy_single_level
    result = HTM::Models::Tag.expand_hierarchy("database")

    assert_equal ["database"], result
  end

  def test_expand_hierarchy_two_levels
    result = HTM::Models::Tag.expand_hierarchy("database:postgresql")

    assert_equal ["database", "database:postgresql"], result
  end

  def test_expand_hierarchy_three_levels
    result = HTM::Models::Tag.expand_hierarchy("database:postgresql:extensions")

    assert_equal [
      "database",
      "database:postgresql",
      "database:postgresql:extensions"
    ], result
  end

  def test_expand_hierarchy_four_levels
    result = HTM::Models::Tag.expand_hierarchy("database:postgresql:extensions:pgvector")

    assert_equal [
      "database",
      "database:postgresql",
      "database:postgresql:extensions",
      "database:postgresql:extensions:pgvector"
    ], result
  end

  def test_expand_hierarchy_empty_string
    result = HTM::Models::Tag.expand_hierarchy("")

    assert_equal [], result
  end

  def test_expand_hierarchy_nil
    result = HTM::Models::Tag.expand_hierarchy(nil)

    assert_equal [], result
  end

  # ==========================================================================
  # Tag.most_specific tests
  # ==========================================================================

  def test_most_specific_drops_the_ancestors_of_another_name
    names = %w[database database:postgresql database:postgresql:extensions web]

    assert_equal %w[database:postgresql:extensions web], HTM::Models::Tag.most_specific(names)
  end

  def test_most_specific_keeps_siblings_duplicates_once_and_the_order_given
    assert_equal %w[database:postgresql database:mysql], HTM::Models::Tag.most_specific(%w[database:postgresql database:mysql database:mysql])
    assert_equal %w[data database:sql], HTM::Models::Tag.most_specific(%w[data database:sql])
    assert_empty HTM::Models::Tag.most_specific([])
  end

  # ==========================================================================
  # Tag.under_sql / Tag.paths_sql tests
  # ==========================================================================

  def test_under_sql_matches_the_tag_and_what_is_under_it
    matches = lambda do |name, wanted|
      HTM.db.fetch("SELECT #{HTM::Models::Tag.under_sql('?', '?')} AS under", name, wanted, name, wanted).first[:under]
    end

    assert matches.call('database', 'database')
    assert matches.call('database:postgresql:extensions', 'database')
    assert matches.call('database:postgresql:extensions', 'database:postgresql')
    refute matches.call('database', 'database:postgresql')
    refute matches.call('database-admin:tools', 'database')
    refute matches.call('web:database', 'database')
  end

  def test_paths_sql_lists_each_tag_and_its_ancestors_once
    node = create_test_node("Paths of a node")
    node.add_tags(["devops:kubernetes:pods", "devops:docker"])

    paths = HTM.db.fetch(HTM::Models::Tag.paths_sql('?'), node.id).select_map(:path).sort

    assert_equal %w[devops devops:docker devops:kubernetes devops:kubernetes:pods], paths
  end

  def test_nearest_neighbors_count_the_tag_paths_two_nodes_share
    values = ->(x, y) { HTM::SqlBuilder.sanitize_embedding(Array.new(1960, 0.0) + [x, y]) }
    node = create_test_node("Neighbor paths node")
    cousin = create_test_node("Neighbor paths cousin")
    stranger = create_test_node("Neighbor paths stranger")
    [[node, 0.0], [cousin, 0.1], [stranger, 0.2]].each { |neighbor, y| neighbor.update(embedding: values.call(1.0, y), embedding_dimension: 1962) }
    node.add_tags(["devops:kubernetes:pods"])
    cousin.add_tags(["devops:kubernetes:services", "devops:docker"])
    stranger.add_tags(["cloud:aws"])

    rows = HTM::Robots::Neighbors.unreviewed_with_nearest(Sequel.lit('n.id = ?', node.id), limit: 1, neighbors: 2)

    assert_equal([[cousin.id, 2], [stranger.id, 0]], rows.map { it.values_at(:neighbor_id, :shared_tags) })
  end

  # ==========================================================================
  # NodeTag.link_names tests
  # ==========================================================================

  def test_link_names_links_only_the_most_specific_names
    node = create_test_node("Link names")

    links = HTM::Models::NodeTag.link_names(node_id: node.id, names: %w[cloud cloud:aws:lambda security])

    assert_equal 2, links.size
    assert_equal %w[cloud:aws:lambda security], node.tag_names.sort
  end

  # ==========================================================================
  # Node#add_tags tests
  # ==========================================================================

  def test_node_add_tags_links_the_tag_without_its_ancestors
    node = create_test_node("Test content for tagging")

    node.add_tags("devops:kubernetes:pods")

    assert_equal ["devops:kubernetes:pods"], node.tag_names
    refute HTM::Models::Tag.exists?(name: "devops:kubernetes"), "an ancestor tag should not be created"
  end

  def test_node_add_tags_with_multiple_hierarchical_tags
    node = create_test_node("Test content with multiple tags")

    node.add_tags(["api:rest:json", "database:sql"])

    assert_equal ["api:rest:json", "database:sql"], node.tag_names.sort
  end

  def test_node_add_tags_keeps_siblings
    node = create_test_node("Test content with shared parents")

    node.add_tags(["database:postgresql", "database:mysql"])

    assert_equal ["database:mysql", "database:postgresql"], node.tag_names.sort
  end

  def test_node_add_tags_drops_a_name_given_with_one_under_it
    node = create_test_node("Test content with an ancestor")

    node.add_tags(["database", "database:postgresql"])

    assert_equal ["database:postgresql"], node.tag_names
  end

  def test_node_add_tags_single_level_tag
    node = create_test_node("Simple tag test")

    node.add_tags("testing")

    tag_names = node.tag_names

    assert_equal ["testing"], tag_names
  end

  # ==========================================================================
  # LongTermMemory#add_tag tests
  # ==========================================================================

  def test_ltm_add_tag_links_the_tag_without_its_ancestors
    node = create_test_node("LTM tag test content")
    ltm = @htm.long_term_memory

    ltm.add_tag(node_id: node.id, tag: "cloud:aws:lambda")

    assert_equal ["cloud:aws:lambda"], linked_tag_names(node)
  end

  def test_ltm_add_tag_handles_duplicates_gracefully
    node = create_test_node("Duplicate tag test")
    ltm = @htm.long_term_memory

    # Add same tag twice
    ltm.add_tag(node_id: node.id, tag: "testing:unit")
    ltm.add_tag(node_id: node.id, tag: "testing:unit")

    # Should not have duplicates
    assert_equal ["testing:unit"], linked_tag_names(node)
  end

  # ==========================================================================
  # Integration tests - full remember flow
  # ==========================================================================

  def test_remember_with_manual_tags_links_only_those_tags
    node_id = @htm.remember(
      "PostgreSQL is an excellent database",
      tags: ["database:postgresql:extensions"]
    )

    assert_equal ["database:postgresql:extensions"], HTM::Models::Node[node_id].tag_names
  end

  def test_nodes_by_topic_finds_nodes_under_a_parent_tag
    # Create a node with a deep tag
    node_id = @htm.remember(
      "pgvector enables vector similarity search in PostgreSQL",
      tags: ["database:postgresql:extensions:pgvector"]
    )

    ltm = @htm.long_term_memory

    # The parent tags are found by prefix, though the node is not linked to them
    ["database", "database:postgresql"].each do |parent|
      assert_includes ltm.nodes_by_topic(parent).map { it[:id] || it['id'] }, node_id, "Node should be found under '#{parent}'"
      refute_includes ltm.nodes_by_topic(parent, exact: true).map { it[:id] || it['id'] }, node_id
    end
    assert_includes ltm.nodes_by_topic("database:postgresql:extensions:pgvector", exact: true).map { it[:id] || it['id'] }, node_id
  end

  def test_search_by_tags_finds_nodes_under_a_parent_tag
    deep = @htm.remember("pgvector stores embeddings", tags: ["database:postgresql:extensions"])
    other = @htm.remember("React renders components", tags: ["web:frontend:react"])
    both = @htm.remember("A web console for PostgreSQL", tags: ["database:postgresql", "web:frontend"])
    ltm = @htm.long_term_memory
    mine = [deep, other, both]
    found = ->(tags, match) { ltm.search_by_tags(tags:, match:, limit: 100).map { it['id'] } & mine }

    assert_equal [deep, both].sort, found.call(%w[database], :any).sort
    assert_equal [deep, both].sort, found.call(%w[database:postgresql], :any).sort
    assert_equal mine.sort, found.call(%w[database web], :any).sort
    assert_equal [both], found.call(%w[database web], :all)
    assert_equal [both], found.call(%w[database web web], :all)
    assert_empty found.call(%w[database:postgresql:extensions web], :all)
  end

  def test_popular_tags_counts_the_tags_nodes_carry
    # Create nodes with deep tags
    @htm.remember("Content about AI", tags: ["ai:machine-learning:deep-learning"])
    @htm.remember("More AI content", tags: ["ai:machine-learning:deep-learning"])
    @htm.remember("Even more AI", tags: ["ai:nlp:transformers"])

    popular = @htm.long_term_memory.popular_tags(limit: 1000).to_h { [it[:name], it[:usage_count]] }

    assert_equal 2, popular["ai:machine-learning:deep-learning"]
    assert_equal 1, popular["ai:nlp:transformers"]
    refute_includes popular.keys, "ai"
  end

  private

  def linked_tag_names(node)
    HTM::Models::NodeTag.join(:tags, id: :tag_id).where(node_id: node.id).select_map(Sequel[:tags][:name]).sort
  end

  def create_test_node(content)
    # Make content unique by appending timestamp and random number
    unique_content = "#{content} [test:#{Time.now.to_f}:#{rand(100_000)}]"
    token_count = HTM.count_tokens(unique_content)
    node = HTM::Models::Node.create(
      content: unique_content,
      token_count: token_count,
      content_hash: Digest::SHA256.hexdigest(unique_content)
    )

    # Associate with robot
    HTM::Models::RobotNode.create(
      robot_id: @htm.robot_id,
      node_id: node.id
    )

    node
  end

  # Clean up old test tags from previous test runs (safe to run before HTM instance exists)
  def cleanup_old_test_tags
    test_prefixes = %w[ai api cloud database devops security testing web]
    test_prefixes.each do |prefix|
      # Only delete orphaned tags (not associated with any nodes)
      HTM::Models::Tag.where(Sequel.like(:name, "#{prefix}%")).orphaned.delete
    end
  rescue Sequel::Error
    # Ignore cleanup errors
  end

  # Clean up data from the current test
  def cleanup_current_test_data
    return unless @htm

    robot_id = @htm.robot_id

    # Get all node IDs for this robot
    node_ids = HTM::Models::RobotNode.where(robot_id: robot_id).select_map(:node_id)

    if node_ids.any?
      # Delete node_tags for these nodes
      HTM::Models::NodeTag.where(node_id: node_ids).delete

      # Delete robot_nodes
      HTM::Models::RobotNode.where(robot_id: robot_id).delete

      # Delete nodes
      HTM::Models::Node.where(id: node_ids).delete
    end

    # Clean up test tags we created
    test_prefixes = %w[ai api cloud database devops security testing web]
    test_prefixes.each do |prefix|
      # Use orphaned scope to only delete tags not used by other tests
      HTM::Models::Tag.where(Sequel.like(:name, "#{prefix}%")).orphaned.delete
    end

    # Delete the test robot
    HTM::Models::Robot.where(id: robot_id).delete
  rescue Sequel::Error
    # Ignore cleanup errors
  end
end
