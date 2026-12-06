# frozen_string_literal: true

require_relative 'test_helper'
require 'htm/admin'
require 'minitest/mock'
require 'securerandom'
require 'stringio'

# HTM::Jobs::GenerateRelationshipsJob: edges to a node's nearest neighbors by
# embedding. (Edges from shared entities: entity_relationships_test.rb.)
class GenerateRelationshipsJobTest < Minitest::Test
  JOB = HTM::Jobs::GenerateRelationshipsJob

  # Test embeddings live in dimensions no other test's embedding uses, so
  # only the nodes of one test are ever close to each other
  FIRST_DIMENSION = 1990

  def setup
    skip_without_database
    configure_htm_with_mocks
    cleanup_test_data
  end

  def teardown
    return unless database_available?

    cleanup_test_data
  end

  # --- Guard clauses ---

  def test_skips_when_node_not_found
    # Should not raise, just log a warning
    JOB.perform(node_id: 0)
  end

  def test_a_node_without_an_embedding_gets_no_edges
    node = create_node("No embedding")
    create_node("Has one", [1.0, 0.0])

    JOB.perform(node_id: node.id)

    assert_equal 0, edges_from(node).count
  end

  def test_a_node_with_no_similar_neighbor_gets_no_edges
    node = create_node("Alone", [1.0, 0.0])

    assert_equal 0, JOB.relate(node.id)
    assert_equal 0, edges_from(node).count
  end

  # --- Edge creation ---

  def test_links_a_node_to_a_similar_node_in_both_directions
    node_a = create_node("A", [1.0, 0.0])
    node_b = create_node("B", [0.8, 0.6])

    JOB.perform(node_id: node_a.id)

    assert_equal([%w[embedding_similarity related_to]], edge(node_a, node_b).map { it.values_at(0, 2) })
    assert_in_delta 0.8, edge(node_a, node_b).first[1], 0.001
    assert_equal edge(node_a, node_b), edge(node_b, node_a)
  end

  def test_the_weight_is_the_cosine_similarity
    node_a = create_node("A", [1.0, 0.0])
    same = create_node("Same direction", [2.0, 0.0])
    close = create_node("Close", [0.96, 0.28])

    JOB.perform(node_id: node_a.id)

    assert_in_delta 1.0, edge(node_a, same).first[1], 0.001
    assert_in_delta 0.96, edge(node_a, close).first[1], 0.001
  end

  def test_relate_returns_the_number_of_neighbors_linked
    node_a = create_node("Hub", [1.0, 0.0])
    3.times { create_node("Spoke #{it}", [0.9, 0.1 * (it + 1)]) }

    assert_equal 3, JOB.relate(node_a.id)
    assert_equal 3, edges_from(node_a).count
  end

  def test_does_not_create_self_edge
    node_a = create_node("Self", [1.0, 0.0])
    create_node("Other", [1.0, 0.0])

    JOB.perform(node_id: node_a.id)

    assert_nil HTM::Models::NodeRelationship.first(source_id: node_a.id, target_id: node_a.id)
  end

  # --- Which neighbors are linked ---

  def test_skips_a_neighbor_below_min_similarity
    node_a = create_node("A", [1.0, 0.0])
    far = create_node("Far", [0.6, 0.8])
    unrelated = create_node("Unrelated", [0.0, 1.0])

    JOB.perform(node_id: node_a.id)

    assert_in_delta 0.7, HTM.configuration.relationship_min_similarity, 0.001
    assert_empty edge(node_a, far)
    assert_empty edge(node_a, unrelated)
  end

  def test_min_similarity_is_a_setting
    node_a = create_node("A", [1.0, 0.0])
    far = create_node("Far", [0.6, 0.8])

    HTM.configuration.stub(:relationship_min_similarity, 0.5) { JOB.perform(node_id: node_a.id) }

    assert_in_delta 0.6, edge(node_a, far).first[1], 0.001
  end

  def test_links_only_the_nearest_max_neighbors
    node_a = create_node("A", [1.0, 0.0])
    nearest = create_node("Nearest", [1.0, 0.05])
    near = create_node("Near", [1.0, 0.2])
    farther = create_node("Farther", [1.0, 0.5])

    HTM.configuration.stub(:relationship_max_neighbors, 2) { JOB.perform(node_id: node_a.id) }

    assert_equal 10, HTM.configuration.relationship_max_neighbors
    assert_equal [nearest.id, near.id], edges_from(node_a).order(Sequel.desc(:weight)).select_map(:target_id)
    assert_empty edge(node_a, farther)
  end

  def test_a_soft_deleted_node_is_not_a_neighbor
    node_a = create_node("A", [1.0, 0.0])
    deleted = create_node("Deleted", [1.0, 0.0])
    deleted.soft_delete!

    JOB.perform(node_id: node_a.id)

    assert_empty edge(node_a, deleted)
  end

  def test_shared_tags_alone_give_no_edge
    node_a = create_node("A", [1.0, 0.0])
    node_b = create_node("B", [0.0, 1.0])
    [node_a, node_b].each { it.add_tags(["nrjob#{@run}:shared"]) }

    JOB.perform(node_id: node_a.id)

    assert_empty edge(node_a, node_b)
  ensure
    HTM::Models::Tag.dataset.unfiltered.where(Sequel.like(:name, "nrjob#{@run}%")).delete
  end

  # --- Propositions ---

  def test_a_proposition_is_not_linked_to_its_source_or_its_siblings
    source = create_node("Source", [1.0, 0.0])
    first = create_node("First proposition", [1.0, 0.01])
    second = create_node("Second proposition", [1.0, 0.02])
    other = create_node("Another memory", [1.0, 0.03])
    [first, second].each { derive(it, source) }

    [source, first].each { JOB.perform(node_id: it.id) }

    assert_empty edge(first, source)
    assert_empty edge(first, second)
    assert_equal 1, edge(first, other).size
    assert_equal 1, edge(source, other).size
  end

  # --- Idempotency ---

  def test_running_twice_does_not_duplicate_edges
    node_a = create_node("A", [1.0, 0.0])
    node_b = create_node("B", [1.0, 0.1])

    2.times { JOB.perform(node_id: node_a.id) }

    assert_equal 1, edge(node_a, node_b).size
  end

  def test_a_rerun_refreshes_the_weight
    node_a = create_node("A", [1.0, 0.0])
    node_b = create_node("B", [1.0, 0.0])
    JOB.perform(node_id: node_a.id)
    before = edge(node_a, node_b).first[1]

    node_b.update(embedding: embedding([0.8, 0.6]))
    JOB.perform(node_id: node_a.id)

    assert_in_delta 1.0, before, 0.001
    assert_in_delta 0.8, edge(node_a, node_b).first[1], 0.001
  end

  # --- Constants ---

  def test_origins
    assert_equal %w[embedding_similarity entity_cooccurrence], JOB::ORIGINS
  end

  def test_min_weight_threshold_constant
    assert_in_delta 0.1, HTM::Jobs::MIN_WEIGHT_THRESHOLD
  end

  def test_max_edges_per_node_constant
    assert_equal 50, HTM::Jobs::MAX_EDGES_PER_NODE
  end

  private

  # @param values [Array<Float>] the vector's values in the test dimensions
  # @return [String] sparsevec text
  def embedding(values)
    HTM::SqlBuilder.sanitize_embedding(Array.new(FIRST_DIMENSION, 0.0) + values)
  end

  def create_node(label, values = nil)
    @run ||= SecureRandom.hex(4)
    content = "#{label} #{@run} [NR_JOB_TEST]"
    attrs = { content:, content_hash: Digest::SHA256.hexdigest(content) }
    attrs.merge!(embedding: embedding(values), embedding_dimension: FIRST_DIMENSION + values.size) if values
    HTM::Models::Node.create(attrs)
  end

  def derive(proposition, source)
    HTM::Models::NodeLink.create(from_node_id: proposition.id, to_node_id: source.id, kind: 'derived_from',
                                 process: 'proposition_job')
  end

  def edges_from(node) = HTM::Models::NodeRelationship.where(source_id: node.id)

  # [origin, weight, rel_type] of each edge from one node to another
  def edge(from, to)
    HTM::Models::NodeRelationship.where(source_id: from.id, target_id: to.id).select_map(%i[origin weight rel_type])
  end

  def cleanup_test_data
    return unless database_available?

    # Deleting nodes cascades to node_relationships, node_links and node_tags via FK ON DELETE CASCADE
    HTM::Models::Node.dataset.unfiltered
                     .where(Sequel.like(:content, '%[NR_JOB_TEST]%'))
                     .delete
  end
end

# What starts GenerateRelationshipsJob, and `htm db rebuild_relationships`
class RelationshipTriggersTest < Minitest::Test
  JOB = HTM::Jobs::GenerateRelationshipsJob

  def setup
    skip_without_database
    configure_htm_with_mocks
    @run = SecureRandom.hex(4)
    @nodes = []
  end

  def teardown
    return unless database_available? && @nodes

    HTM::Models::Node.dataset.unfiltered.where(id: @nodes.map(&:id)).delete
  end

  def test_the_embedding_job_queues_the_relationships_job
    node = create_node("Embed me")

    jobs = enqueued { HTM::Jobs::GenerateEmbeddingJob.perform(node_id: node.id) }

    assert_equal [[JOB, { node_id: node.id }]], jobs
    refute_nil node.reload.embedding
  end

  def test_the_embedding_job_queues_nothing_for_a_node_already_embedded
    node = create_node("Embedded", [1.0, 0.0])

    assert_empty(enqueued { HTM::Jobs::GenerateEmbeddingJob.perform(node_id: node.id) })
  end

  def test_the_tags_job_does_not_queue_the_relationships_job
    node = create_node("Tag me")

    jobs = HTM::TagService.stub(:extract, ["trig#{@run}:a"]) do
      enqueued { HTM::Jobs::GenerateTagsJob.perform(node_id: node.id) }
    end

    assert_empty jobs
    assert_equal ["trig#{@run}:a"], node.tag_names
  ensure
    HTM::Models::Tag.dataset.unfiltered.where(Sequel.like(:name, "trig#{@run}%")).delete
  end

  def test_rebuild_relationships_replaces_the_job_edges_and_keeps_explicit_ones
    first = create_node("First", [1.0, 0.0])
    second = create_node("Second", [1.0, 0.0])
    third = create_node("Third", [0.0, 1.0])
    edge(first, third, 'embedding_similarity')
    edge(third, first, 'explicit')
    out = StringIO.new

    counts = HTM::Admin::DatabaseCommands::Console.new(out:).rebuild_relationships

    assert_equal 0, counts[:failed]
    assert_operator counts[:ok], :>=, 3
    assert_equal [[second.id, 'embedding_similarity']], edges_from(first)
    assert_equal [[first.id, 'explicit']], edges_from(third)
    assert_includes out.string, "Rebuild complete!"
  end

  private

  # The [job, params] pairs enqueued while the block runs
  def enqueued(&)
    jobs = []
    HTM::JobAdapter.stub(:enqueue, ->(job, **params) { jobs << [job, params] }, &)
    jobs
  end

  def create_node(label, values = nil)
    content = "#{label} #{@run} relationship triggers"
    attrs = { content:, content_hash: Digest::SHA256.hexdigest(content) }
    if values
      attrs.merge!(embedding: HTM::SqlBuilder.sanitize_embedding(Array.new(1970, 0.0) + values), embedding_dimension: 1970 + values.size)
    end
    HTM::Models::Node.create(attrs).tap { @nodes << it }
  end

  def edge(from, to, origin)
    HTM.db[:node_relationships].insert(source_id: from.id, target_id: to.id, rel_type: 'related_to', weight: 0.5,
                                       origin:, created_at: Time.now, updated_at: Time.now)
  end

  def edges_from(node) = HTM.db[:node_relationships].where(source_id: node.id).select_map(%i[target_id origin])
end
