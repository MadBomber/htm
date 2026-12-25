# frozen_string_literal: true

require_relative 'test_helper'
require 'securerandom'

# How the propositions of one source are embedded and tagged: each alone,
# together, or with the tags of their source (proposition.tag_mode)
class PropositionEnrichmentTest < Minitest::Test
  JOBS = HTM::Jobs
  ENRICHMENT = JOBS::PropositionEnrichment

  # Callables that also take several texts; each call is recorded in +calls+
  Batching = Struct.new(:calls, :single, :batched) do
    def call(text, *) = (calls << text) && single.call(text)
    def batch(texts, *) = (calls << texts) && batched.call(texts)
  end

  def setup
    skip_without_database
    configure_htm_with_mocks
    @prefix = "enrich#{SecureRandom.hex(4)}"
    @robot = HTM::Models::Robot.create(name: @prefix)
    @source = HTM::Models::Node.create(content: "#{@prefix} source", token_count: 3)
    @texts = Array.new(3) { "#{@prefix} proposition number #{it}" }
  end

  def teardown
    return unless database_available? && @prefix

    ids = HTM::Models::Node.dataset.unfiltered.where(Sequel.like(:content, "#{@prefix}%")).select_map(:id)
    HTM::Models::RobotNode.dataset.unfiltered.where(node_id: ids).delete
    HTM::Models::Node.dataset.unfiltered.where(id: ids).delete
    HTM::Models::Tag.dataset.unfiltered.where(Sequel.like(:name, "#{@prefix}%")).delete
    @robot.destroy
    [HTM::EmbeddingService, HTM::TagService].each(&:reset_circuit_breaker!)
    reset_htm_configuration
  end

  # Which jobs run

  def test_by_default_each_proposition_has_its_own_tag_call
    assert_equal :each, HTM::Config.new.proposition_tag_mode
    batching_tags { flunk 'no batch call by default' }

    propose

    assert_equal @texts, @tag_calls
  end

  def test_callables_for_one_text_get_one_job_per_node_in_every_mode
    HTM.config.proposition.tag_mode = :batch

    assert_equal ([JOBS::GenerateEmbeddingJob] * 2) + ([JOBS::GenerateTagsJob] * 2), ENRICHMENT.jobs([1, 2]).map(&:first)
  end

  def test_callables_for_several_texts_share_jobs_when_the_settings_allow
    batching_tags { [] }
    batching_embeddings { [] }
    together = [[JOBS::GenerateEmbeddingsBatchJob, { node_ids: [1, 2] }], [JOBS::GenerateTagsBatchJob, { node_ids: [1, 2] }]]
    HTM.config.proposition.tag_mode = :batch

    assert_equal together, ENRICHMENT.jobs([1, 2])
    assert_equal [JOBS::GenerateEmbeddingJob, JOBS::GenerateTagsJob], ENRICHMENT.jobs([1]).map(&:first), 'one node needs no batch'
    HTM.config.proposition.batch_embeddings = false
    HTM.config.proposition.tag_mode = :inherit

    assert_equal [JOBS::GenerateEmbeddingJob] * 2, ENRICHMENT.jobs([1, 2]).map(&:first)
  end

  def test_an_unknown_mode_is_refused
    config = HTM::Config.new
    config.proposition.tag_mode = :some

    assert_raises(Anyway::Config::ValidationError) { config.validate_proposition_tag_mode }
  end

  def test_what_was_stored_before_a_failure_is_still_enriched
    stored = JOBS::GeneratePropositionsJob.method(:store_proposition)
    failing = lambda do |text, **options, &block|
      raise Sequel::DatabaseError, 'disk full' if text == @texts.last

      stored.call(text, **options, &block)
    end

    JOBS::GeneratePropositionsJob.stub(:store_proposition, failing) { propose }

    assert_equal @texts.first(2), propositions.reject { it.embedding.nil? }.map(&:content)
  end

  # batch

  def test_a_batch_gives_each_proposition_its_own_tags_with_one_call
    HTM.config.proposition.tag_mode = :batch
    batching_tags { "[2] #{tag('b')}\n[1] #{tag('a')}, #{tag('shared')}\n[3] NONE" }

    propose

    assert_equal [@texts], @tag_calls
    assert_equal [[tag('a'), tag('shared')], [tag('b')], []], tags_of_propositions
  end

  def test_a_batch_with_a_wrong_number_of_lists_is_done_one_at_a_time
    HTM.config.proposition.tag_mode = :batch
    batching_tags { "[1] #{tag('wrong')}\n[2] #{tag('wrong')}" }

    propose

    assert_equal [@texts, *@texts], @tag_calls
    assert_equal [[tag('single-0')], [tag('single-1')], [tag('single-2')]], tags_of_propositions
  end

  def test_with_the_circuit_open_a_batch_is_not_retried
    HTM.config.proposition.tag_mode = :batch
    batching_tags { raise HTM::CircuitBreakerOpenError, 'open' }

    propose

    assert_equal [@texts], @tag_calls
    assert_equal [[], [], []], tags_of_propositions
  end

  def test_embeddings_are_stored_from_one_request
    batching_embeddings { |texts| texts.map { [it[/\d+\z/].to_f + 1, 1.0] } }

    propose

    assert_equal [@texts], @embedding_calls
    first_values = HTM.db[:nodes].where(content: @texts).order(:content).select_map(Sequel.cast(:embedding, String))
                      .map { it[/1:([\d.]+)/, 1].to_f }

    assert_equal [1.0, 2.0, 3.0], first_values
  end

  def test_a_failed_embedding_request_is_done_one_at_a_time
    batching_embeddings { |texts| texts.drop(1).map { [1.0] } }

    propose

    assert_equal [@texts, *@texts], @embedding_calls
    assert(propositions.all?(&:embedding))
  end

  def test_a_long_list_is_sent_in_several_batches
    batching_tags { |texts| texts.map { [tag('many')] } }
    nodes = Array.new(JOBS::GenerateTagsBatchJob::BATCH_SIZE + 2) { HTM::Models::Node.create(content: "#{@prefix} many #{it}", token_count: 3) }

    JOBS::GenerateTagsBatchJob.perform(node_ids: nodes.map(&:id))

    assert_equal [JOBS::GenerateTagsBatchJob::BATCH_SIZE, 2], @tag_calls.map(&:size)
    assert_equal nodes.size, HTM::Models::Tag.first(name: tag('many')).usage_count
  end

  # inherit

  def test_inherited_tags_need_no_call_whichever_job_ends_last
    HTM.config.proposition.tag_mode = :inherit
    batching_tags { flunk 'no batch call' }
    HTM::Models::NodeTag.link_names(node_id: @source.id, names: [tag('manual')])
    propose

    assert_empty @tag_calls
    assert_equal [[tag('manual')]] * 3, tags_of_propositions, 'the source was tagged first'
    JOBS::GenerateTagsJob.perform(node_id: @source.id)

    assert_equal [@source.content], @tag_calls
    assert_equal [[tag('manual'), tag('single-source')]] * 3, tags_of_propositions, 'the propositions were stored first'
  end

  def test_a_soft_deleted_link_is_not_inherited_again
    propose
    HTM::Models::NodeTag.link_names(node_id: @source.id, names: [tag('a')])

    assert_equal 3, HTM::TagPropagation.to_propositions(@source.id)
    HTM::Models::NodeTag.first(node_id: propositions.first.id).soft_delete!

    assert_equal 0, HTM::TagPropagation.to_propositions(@source.id)
    assert_equal 2, HTM::Models::Tag.first(name: tag('a')).node_tags_dataset.where(node_id: propositions.map(&:id)).count
  end

  private

  def tag(name) = "#{@prefix}:#{name}"

  def propose
    stub_extracted_propositions(@texts) { JOBS::GeneratePropositionsJob.perform(node_id: @source.id, robot_id: @robot.id) }
  end

  # The single call tags "... number 2" with "single-2", the source with "single-source"
  def batching_tags(&batched)
    @tag_calls = []
    HTM.config.tag_extractor = Batching.new(@tag_calls, ->(text) { [tag("single-#{text.split.last}")] }, batched)
  end

  def batching_embeddings(&batched)
    @embedding_calls = []
    HTM.config.embedding_generator = Batching.new(@embedding_calls, ->(_text) { [1.0] }, batched)
  end

  def propositions = HTM::Models::Node.where(content: @texts).order(:content).all

  def tags_of_propositions = propositions.map { it.tag_names.sort }
end
