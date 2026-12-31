# frozen_string_literal: true

require 'minitest/mock'
require 'securerandom'

# A robot, a source node, recorded model calls and a captured log, for the
# tests that run a background job a second time
module JobRerunSupport
  JOBS = HTM::Jobs

  # Callables that also take several texts; each call is recorded in +calls+
  Batching = Struct.new(:calls, :single, :batched) do
    def call(text, *) = (calls << text) && single.call(text)
    def batch(texts, *) = (calls << texts) && batched.call(texts)
  end

  def setup
    skip_without_database
    configure_htm_with_mocks
    HTM.config.logger = Logger.new(@log = StringIO.new)
    @prefix = "rerun#{SecureRandom.hex(4)}"
    @robot = HTM::Models::Robot.create(name: @prefix)
    @source = create_node('source')
    @texts = Array.new(3) { "#{@prefix} proposition number #{it}" }
    @calls = []
    reset_breakers
  end

  def teardown
    return unless database_available? && @prefix

    ids = HTM::Models::Node.dataset.unfiltered.where(Sequel.like(:content, "#{@prefix}%")).select_map(:id)
    HTM::Models::RobotNode.dataset.unfiltered.where(node_id: ids).delete
    HTM::Models::Node.dataset.unfiltered.where(id: ids).delete
    HTM::Models::Tag.dataset.unfiltered.where(Sequel.like(:name, "#{@prefix}%")).delete
    @robot.destroy
    reset_breakers
    reset_htm_configuration
  end

  private

  def tag(name) = "#{@prefix}:#{name}"

  def stamps(node) = node.refresh.metadata.to_h.fetch('enrichment', {}).keys - ['embedding']

  def create_node(label) = HTM::Models::Node.create(content: "#{@prefix} #{label}", token_count: 3)

  def tag_with(&reply) = HTM.config.tag_extractor = ->(text, _existing) { (@calls << text) && reply.call }

  def propose(texts = @texts)
    stub_extracted_propositions(texts) { JOBS::GeneratePropositionsJob.perform(node_id: @source.id, robot_id: @robot.id) }
  end

  def propositions = HTM::Models::Node.where(content: @texts).order(:content).all

  def reset_breakers
    [HTM::EmbeddingService, HTM::TagService, HTM::PropositionService, HTM::EntityService].each(&:reset_circuit_breaker!)
  end
end
