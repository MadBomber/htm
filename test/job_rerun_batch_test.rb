# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'job_rerun_support'

# Batch jobs: a node that fails does not make a retry repeat the others
class JobRerunBatchTest < Minitest::Test
  include JobRerunSupport

  def test_one_text_the_model_fails_on_does_not_cost_the_others_a_second_call
    nodes = Array.new(3) { create_node("batch #{it}") }
    poisoned = nodes[1].content
    embed_with { |text| text == poisoned ? raise('HTTP 500') : [1.0] }

    assert_raises(HTM::EmbeddingError) { embed_batch(nodes) }
    assert_equal [nodes[0], nodes[2]].map(&:id), embedded(nodes)
    @calls.clear
    assert_raises(HTM::EmbeddingError) { embed_batch(nodes) }

    assert_equal [poisoned], @calls, 'only the unfinished node is tried again'
  end

  def test_a_node_that_fails_for_good_is_logged_and_ends_nothing
    nodes = Array.new(3) { create_node("batch #{it}") }
    embed_with { |text| text == nodes[1].content ? 'no vector' : [1.0] }

    embed_batch(nodes)

    assert_equal [nodes[0], nodes[2]].map(&:id), embedded(nodes)
    assert_includes @log.string, "GenerateEmbeddingJob: Failed for node #{nodes[1].id}"
  end

  def test_in_an_outage_the_batch_stops_at_once
    nodes = Array.new(JOBS::GenerateEmbeddingsBatchJob::BATCH_SIZE + 2) { create_node("batch #{it}") }
    embed_with { raise HTM::CircuitBreakerOpenError, 'open' }

    assert_raises(HTM::CircuitBreakerOpenError) { embed_batch(nodes) }
    assert_equal 1, @calls.size
  end

  def test_a_second_tag_batch_asks_only_about_untagged_nodes
    nodes = Array.new(3) { create_node("batch #{it}") }
    replies = [[[tag('a')], []], [[tag('b')], [tag('c')]]]
    HTM.config.tag_extractor = Batching.new(@calls, nil, ->(_texts) { replies.shift })
    JOBS::GenerateTagsBatchJob.perform(node_ids: nodes.first(2).map(&:id))
    fourth = create_node('batch 3')

    JOBS::GenerateTagsBatchJob.perform(node_ids: [*nodes, fourth].map(&:id))

    assert_equal [nodes.first(2), [nodes[2], fourth]].map { |group| group.map(&:content) }, @calls
    assert_equal [[tag('a')], [], [tag('b')], [tag('c')]], [*nodes, fourth].map(&:tag_names)
  end

  private

  # Embeds each text with the block, alone or as one of a batch
  def embed_with(&vector)
    HTM.config.embedding_generator = Batching.new(@calls, vector, ->(texts) { texts.map(&vector) })
  end

  def embed_batch(nodes) = JOBS::GenerateEmbeddingsBatchJob.perform(node_ids: nodes.map(&:id))

  def embedded(nodes) = HTM::Models::Node.where(id: nodes.map(&:id)).exclude(embedding: nil).order(:id).select_map(:id)
end
