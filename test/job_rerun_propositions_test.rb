# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'job_rerun_support'

# A second run of GeneratePropositionsJob: nothing stored twice, no call
# repeated, and what a failed run left undone is done
class JobRerunPropositionsTest < Minitest::Test
  include JobRerunSupport

  def test_a_finished_propositions_job_asks_nothing_and_stores_nothing_again
    enqueued { propose }
    embed_and_tag(propositions)
    jobs = HTM::PropositionService.stub(:extract_attributed, ->(*, **) { flunk 'the propositions are stored' }) do
      enqueued { JOBS::GeneratePropositionsJob.perform(node_id: @source.id, robot_id: @robot.id) }
    end

    assert_empty jobs
    assert_equal @texts, propositions.map(&:content)
  end

  def test_an_extraction_that_found_nothing_is_not_repeated
    propose([])

    HTM::PropositionService.stub(:extract_attributed, ->(*, **) { flunk 'it was asked before' }) do
      JOBS::GeneratePropositionsJob.perform(node_id: @source.id, robot_id: @robot.id)
    end

    assert_empty propositions
  end

  # The process ended after the propositions were stored, before their jobs were queued
  def test_a_second_run_enriches_the_propositions_that_still_need_it
    down = ->(*, **) { raise Errno::ECONNREFUSED, 'the queue' }
    HTM::JobAdapter.stub(:enqueue, down) { assert_raises(Errno::ECONNREFUSED) { propose } }
    embed_and_tag(propositions.first(1))

    jobs = enqueued { propose }

    assert_equal propositions.drop(1).map(&:id), jobs.flat_map { |_job, params| params.values }.flatten.uniq
  end

  def test_a_run_that_loses_the_database_stores_no_proposition
    failing_store(Sequel::DatabaseDisconnectError.new('gone')) do
      assert_raises(Sequel::DatabaseDisconnectError) { propose }
    end

    assert_empty propositions
    refute HTM::EnrichmentStamp.on?(@source.refresh, :propositions)
    propose

    assert_equal @texts, propositions.map(&:content)
  end

  def test_a_proposition_another_job_stores_first_is_found_on_the_second_try
    failing_store(Sequel::UniqueConstraintViolation.new('content_hash'), times: 1) { propose }

    assert_equal @texts, propositions.map(&:content)
  end

  def test_a_proposition_that_cannot_be_stored_is_left_out_and_logged
    failing_store(Sequel::ValidationFailed.new('bad')) { propose }

    assert_equal @texts.first(2), propositions.map(&:content)
    assert_includes @log.string, 'Sequel::ValidationFailed - bad; the proposition is left out'
  end

  def test_the_job_runs_inside_a_callers_transaction
    HTM.db.transaction { propose }

    assert_equal @texts, propositions.map(&:content)
  end

  def test_inherited_tags_settle_the_propositions_whichever_job_ends_last
    HTM.config.proposition.tag_mode = :inherit
    tag_with { ['NONE'] }
    propose

    assert(propositions.none? { stamps(it).include?('tags') }, 'the source is not tagged yet')
    JOBS::GenerateTagsJob.perform(node_id: @source.id)

    assert(propositions.all? { stamps(it).include?('tags') }, 'the source has no tags to give')
    assert_equal [@source.content], @calls
    @texts = ["#{@prefix} proposition added later"]
    HTM::EnrichmentStamp.clear(@source.id, :propositions)
    propose

    assert_includes stamps(propositions.first), 'tags'
  end

  private

  def embed_and_tag(nodes)
    tag_with { [tag('done')] }
    nodes.each do |node|
      JOBS::GenerateEmbeddingJob.perform(node_id: node.id)
      JOBS::GenerateTagsJob.perform(node_id: node.id)
    end
  end

  # Runs the block while storing the last proposition raises +error+, at most +times+ times
  def failing_store(error, times: 99, &)
    store = JOBS::GeneratePropositionsJob.method(:store_proposition)
    failing = lambda do |text, **options, &block|
      raise error if text == @texts.last && (times -= 1) >= 0

      store.call(text, **options, &block)
    end
    JOBS::GeneratePropositionsJob.stub(:store_proposition, failing, &)
  end

  # The [job, params] pairs enqueued while the block runs
  def enqueued(&)
    jobs = []
    HTM::JobAdapter.stub(:enqueue, ->(job, **params) { jobs << [job, params] }, &)
    jobs
  end
end
