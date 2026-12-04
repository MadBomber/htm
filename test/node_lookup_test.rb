# frozen_string_literal: true

require_relative 'test_helper'
require 'minitest/mock'
require 'securerandom'

# HTM::Jobs::NodeLookup, shared by the background jobs
class NodeLookupTest < Minitest::Test
  # A job class built only for these tests
  class SampleJob
    extend HTM::Jobs::NodeLookup

    def self.lookup(node_id) = find_node(node_id)
  end

  def setup
    skip_without_database
    configure_htm_with_mocks
  end

  def teardown
    return unless @node && database_available?

    HTM::Models::Node.dataset.unfiltered.where(id: @node.id).delete
  end

  def test_find_node_is_private
    refute SampleJob.respond_to?(:find_node)
  end

  def test_every_job_uses_it
    [HTM::Jobs::GenerateEmbeddingJob, HTM::Jobs::GenerateTagsJob,
     HTM::Jobs::GeneratePropositionsJob, HTM::Jobs::GenerateRelationshipsJob].each do |job|
      assert job.singleton_class.include?(HTM::Jobs::NodeLookup), "#{job} should extend NodeLookup"
    end
  end

  def test_find_node_returns_an_active_node
    @node = HTM::Models::Node.create(content: "node lookup #{SecureRandom.hex(8)}", token_count: 3)

    assert_equal @node.id, SampleJob.lookup(@node.id).id
  end

  def test_find_node_warns_under_the_job_name_when_the_node_is_gone
    @node = HTM::Models::Node.create(content: "node lookup #{SecureRandom.hex(8)}", token_count: 3)
    @node.soft_delete!
    warnings = []

    HTM.logger.stub(:warn, ->(message) { warnings << message }) do
      assert_nil SampleJob.lookup(@node.id)
    end

    assert_equal ["SampleJob: Node #{@node.id} not found"], warnings
  end
end
