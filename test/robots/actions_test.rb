# frozen_string_literal: true

require_relative '../test_helper'
require 'minitest/mock'
require 'securerandom'

# HTM::Robots::Actions: the database operations behind the robot tools
class RobotsActionsTest < Minitest::Test
  PREFIX = 'robotsactions'

  def setup
    skip_without_database
    configure_htm_with_mocks

    @robot = HTM::Models::Robot.create(name: "robots-actions-#{SecureRandom.hex(6)}")
    @nodes = []
  end

  def teardown
    return unless database_available?

    ids = @nodes.map(&:id) + HTM::Models::Node.with_deleted.where(Sequel.like(:content, "#{PREFIX}%")).select_map(:id)
    HTM::Models::NodeTag.with_deleted.where(node_id: ids).delete
    HTM::Models::RobotNode.with_deleted.where(node_id: ids).delete
    HTM::Models::Node.dataset.unfiltered.where(id: ids).delete
    HTM::Models::RobotNode.with_deleted.where(robot_id: @robot.id).delete if @robot
    HTM::Models::Robot.where(id: @robot.id).delete if @robot
    HTM::Models::Tag.dataset.unfiltered.where(Sequel.like(:name, "#{PREFIX}%")).delete
  end

  def test_tag_move_renames_a_subtree
    move = HTM::Robots::Actions::TagMove.new(from: 'a', into: 'b')

    assert_equal 'b', move.rename('a')
    assert_equal 'b:x:y', move.rename('a:x:y')
  end

  def test_tag_move_validate_rejects_self_merge_and_descendants
    assert_raises(ArgumentError) { HTM::Robots::Actions::TagMove.new(from: 'a', into: 'a').validate! }
    assert_raises(ArgumentError) { HTM::Robots::Actions::TagMove.new(from: 'a', into: 'a:b').validate! }
  end

  def test_merge_tags_counts_moved_links
    node = make_node(tags: ["#{PREFIX}:moved"])

    result = HTM::Robots::Actions.merge_tags(from: "#{PREFIX}:moved", into: "#{PREFIX}:kept")

    assert_equal 1, result[:tags_retired]
    assert_operator result[:links_moved], :>=, 1
    assert_includes node.refresh.tag_names, "#{PREFIX}:kept"
  end

  def test_merge_tags_retags_nodes_and_retires_the_old_subtree
    parent = make_node(tags: ["#{PREFIX}:llms"])
    child = make_node(tags: ["#{PREFIX}:llms:embedding"])

    result = HTM::Robots::Actions.merge_tags(from: "#{PREFIX}:llms", into: "#{PREFIX}:llm")

    assert_equal({ tags_retired: 2, links_moved: 2 }, result)
    assert_equal ["#{PREFIX}:llm"], parent.refresh.tag_names
    assert_equal ["#{PREFIX}:llm:embedding"], child.refresh.tag_names
    assert HTM::Models::Tag.with_deleted.first(name: "#{PREFIX}:llms").deleted?
  end

  def test_merge_tags_moves_the_subtree_of_a_level_no_tag_stands_for
    node = make_node(tags: ["#{PREFIX}:llms:embedding"])

    result = HTM::Robots::Actions.merge_tags(from: "#{PREFIX}:llms", into: "#{PREFIX}:llm")

    assert_equal({ tags_retired: 1, links_moved: 1 }, result)
    assert_equal ["#{PREFIX}:llm:embedding"], node.refresh.tag_names
    assert_raises(ArgumentError) { HTM::Robots::Actions.merge_tags(from: "#{PREFIX}:nothing", into: "#{PREFIX}:llm") }
  end

  def test_merge_tags_refuses_merging_into_a_descendant
    make_node(tags: ["#{PREFIX}:a"])

    assert_raises(ArgumentError) { HTM::Robots::Actions.merge_tags(from: "#{PREFIX}:a", into: "#{PREFIX}:a:b") }
  end

  def test_merge_nodes_moves_links_and_retires_duplicates
    keep = make_node(tags: ["#{PREFIX}:keep"], access_count: 2)
    drop = make_node(tags: ["#{PREFIX}:drop"], access_count: 3)
    HTM::Models::RobotNode.create(robot_id: @robot.id, node_id: drop.id, remember_count: 1)

    HTM::Robots::Actions.merge_nodes(keep_id: keep.id, drop_ids: [drop.id])

    keep.refresh
    assert_equal 5, keep.access_count
    assert_includes keep.tag_names, "#{PREFIX}:drop"
    assert HTM::Models::RobotNode.first(robot_id: @robot.id, node_id: keep.id)
    dropped = HTM::Models::Node.with_deleted.first(id: drop.id)
    assert dropped.deleted?
    assert link(drop.id, keep.id, 'merged_into')
  end

  def test_merge_nodes_rewrites_content_and_rehashes
    keep = make_node
    drop = make_node
    original = keep.content
    merged = "#{PREFIX} merged #{SecureRandom.hex(4)}"

    HTM::Models::Node.where(id: keep.id).update(embedding: HTM::SqlBuilder.sanitize_embedding([0.1] * 768), embedding_dimension: 768)
    HTM::EnrichmentStamp.mark(keep.id, :entities)
    enqueued = []

    HTM::JobAdapter.stub(:enqueue, ->(job, **params) { enqueued << [job, params, HTM.db.in_transaction?] }) do
      HTM::Robots::Actions.merge_nodes(keep_id: keep.id, drop_ids: [drop.id], content: merged)
    end

    keep.refresh
    assert_equal merged, keep.content
    assert_equal HTM::Models::Node.generate_content_hash(merged), keep.content_hash
    assert_nil keep.embedding, "the stale embedding must go so the job re-embeds the new content"
    assert_nil keep.metadata.to_h.dig('enrichment', 'entities'), "entity extraction has not examined the new content"
    assert_equal [[HTM::Jobs::GenerateEmbeddingJob, { node_id: keep.id }, false],
                  [HTM::Jobs::GenerateTagsJob, { node_id: keep.id }, false]], enqueued
    version = HTM::Models::Node.with_deleted.exclude(id: keep.id).first(content: original)
    assert version&.deleted?, "the pre-merge content is kept as a retired version"
    assert_equal 'changed', link(keep.id, version.id, 'supersedes').transition
  end

  def test_reword_gives_the_node_its_new_wording_and_drops_what_described_the_old
    keep = make_node
    text = "#{PREFIX} reworded #{SecureRandom.hex(4)}"
    HTM::Models::Node.where(id: keep.id).update(embedding: HTM::SqlBuilder.sanitize_embedding([0.1] * 768), embedding_dimension: 768)
    HTM::EnrichmentStamp.mark(keep.id, :entities)
    HTM::EnrichmentStamp.mark(keep.id, :tags)

    HTM::Robots::Actions.reword(keep.refresh, text, HTM::Models::Node.generate_content_hash(text), confidence: 0.4)

    keep.refresh
    assert_equal [text, 'inferred', nil], [keep.content, keep.epistemic_status, keep.embedding]
    assert_in_delta 0.4, keep.confidence
    assert_equal ['tags'], keep.metadata['enrichment'].keys
  end

  def test_merge_nodes_needs_something_to_drop
    keep = make_node

    assert_raises(ArgumentError) { HTM::Robots::Actions.merge_nodes(keep_id: keep.id, drop_ids: [keep.id]) }
  end

  def test_supersede_node_retires_the_stale_node_with_a_reason
    stale   = make_node
    current = make_node

    HTM::Robots::Actions.supersede_node(stale_id: stale.id, current_id: current.id, reason: 'moved',
                                        transition: 'changed', robot_id: @robot.id)

    retired = HTM::Models::Node.with_deleted.first(id: stale.id)
    assert retired.deleted?
    refute_nil retired.valid_until
    superseded = link(current.id, stale.id, 'supersedes')
    assert_equal ['moved', 'changed', @robot.id], [superseded.reason, superseded.transition, superseded.robot_id]
  end

  def test_merge_metadata_leaves_updated_at_alone
    node = make_node
    before = HTM.db[:nodes].where(id: node.id).get(:updated_at)

    HTM::Robots::Actions.merge_metadata(node.id, 'probe' => 1)

    assert_equal before, HTM.db[:nodes].where(id: node.id).get(:updated_at)
    assert_equal 1, node.refresh.metadata['probe']
  end

  def test_archive_nodes_writes_a_digest_and_retires_the_originals
    a = make_node(tags: ["#{PREFIX}:topic"])
    b = make_node(tags: ["#{PREFIX}:topic"])
    htm = HTM.new(robot_name: @robot.name)

    result = HTM::Robots::Actions.archive_nodes(htm: htm, node_ids: [a.id, b.id], summary: "#{PREFIX} digest #{SecureRandom.hex(4)}")
    @nodes << HTM::Models::Node.first(id: result[:digest])

    digest = HTM::Models::Node.first(id: result[:digest])
    assert link(a.id, digest.id, 'archived_into')
    assert link(b.id, digest.id, 'archived_into')
    assert_includes digest.tag_names, "#{PREFIX}:topic"
    assert(HTM::Models::Node.with_deleted.where(id: [a.id, b.id]).all.all?(&:deleted?))
  end

  private

  def link(from, to, kind) = HTM::Models::NodeLink.first(from_node_id: from, to_node_id: to, kind:)

  def make_node(tags: [], access_count: 0)
    node = HTM::Models::Node.create(content: "#{PREFIX} #{SecureRandom.hex(8)}", token_count: 3, access_count: access_count)
    node.add_tags(tags) if tags.any?
    @nodes << node
    node
  end
end
