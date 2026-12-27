# frozen_string_literal: true

require_relative 'test_helper'
require_relative 'job_rerun_support'
require 'active_job'

# The record a step that failed for good leaves (HTM::StepFailures), its
# queries, retrying from it, and job.permanent_failures
class StepFailuresTest < Minitest::Test
  include JobRerunSupport

  Failures = HTM::StepFailures
  Runner = HTM::Jobs::Runner
  TAGS_JOB = 'HTM::Jobs::GenerateTagsJob'

  def teardown
    super
    ActiveJob::Base.queue_adapter = :inline
  end

  # record

  def test_record_keeps_the_step_the_error_and_the_attempts
    Failures.record([@source.id], :tags, HTM::TagError.new("unusable reply\nmore"), attempts: 3)

    failure = Failures.list(node_id: @source.id).first

    assert_equal [@source.id, :tags, 'HTM::TagError', 'unusable reply', 3], failure.to_h.values_at(:node_id, :step, :error_class, :message, :attempts)
    assert_kind_of Time, failure.failed_at
  end

  def test_record_replaces_the_record_of_the_same_step
    Failures.record([@source.id], :tags, HTM::TagError.new('first'))
    Failures.record([@source.id], :tags, HTM::TagError.new('second'), attempts: 2)

    assert_equal([['second', 2]], Failures.list(node_id: @source.id).map { [it.message, it.attempts] })
  end

  def test_record_skips_a_node_that_does_not_exist
    assert_equal 0, Failures.record([-1], :tags, HTM::TagError.new('x'))
  end

  def test_record_never_raises
    HTM.stub(:db, -> { raise Sequel::DatabaseConnectionError, 'down' }) do
      assert_equal 0, Failures.record([@source.id], :tags, HTM::TagError.new('x'))
    end
    assert_includes @log.string, 'StepFailures: could not record'
  end

  def test_first_line_is_cut_and_cleaned
    assert_equal 'a' * Failures::MAX_MESSAGE, Failures.first_line("#{'a' * 2000}\nb")
    assert_equal 'ab', Failures.first_line("a\u0000b")
    assert_equal '', Failures.first_line('')
  end

  # record_job

  def test_record_job_skips_nodes_a_batch_already_finished
    done = create_node('done')
    HTM::EnrichmentStamp.mark(done.id, :tags)

    Failures.record_job(HTM::Jobs::GenerateTagsBatchJob, { node_ids: [done.id, @source.id] }, HTM::TagError.new('x'))

    assert_equal [@source.id], Failures.node_ids(:tags) & [done.id, @source.id]
  end

  def test_record_job_ignores_a_job_without_a_step
    Failures.record_job(Module.new, { node_id: @source.id }, HTM::TagError.new('x'))

    assert_empty Failures.list(node_id: @source.id)
  end

  # Local and queued backends

  def test_an_unusable_reply_is_recorded_on_the_inline_backend
    tag_with { raise HTM::TagError, 'unusable reply' }

    HTM::JobAdapter.enqueue(HTM::Jobs::GenerateTagsJob, node_id: @source.id)

    assert_equal [[:tags, 'HTM::TagError', 'unusable reply', 1]], records
  end

  def test_an_unusable_reply_is_recorded_on_active_job
    tag_with { raise HTM::TagError, 'unusable reply' }

    run_on_active_job

    assert_equal [[:tags, 'HTM::TagError', 'unusable reply', 1]], records
    assert_empty waiting
  end

  def test_a_temporary_failure_then_success_leaves_no_record
    replies = [-> { raise Errno::ECONNREFUSED }, -> { [] }]
    tag_with { replies.shift.call }

    run_on_active_job

    assert_empty records
    run_next

    assert_empty records
    assert_includes stamps(@source), 'tags'
  end

  def test_a_temporary_failure_on_every_try_leaves_one_record
    tag_with { raise Errno::ECONNREFUSED }
    run_on_active_job
    Runner::RETRIES.times do
      assert_empty records
      reset_breakers
      run_next_ignoring_error
    end

    assert_equal [[:tags, 'HTM::TagError', 'Tag extraction failed: Connection refused', Runner::RETRIES + 1]], records
  end

  def test_a_later_success_removes_the_record
    Failures.record([@source.id], :tags, HTM::TagError.new('x'))
    tag_with { [] }

    HTM::Jobs::GenerateTagsJob.perform(node_id: @source.id)

    assert_empty records
    assert_includes stamps(@source), 'tags'
  end

  def test_a_success_that_writes_no_stamp_removes_the_record
    HTM::EnrichmentStamp.mark(@source.id, :tags)
    Failures.record([@source.id], :tags, HTM::TagError.new('x'))

    HTM::Jobs::GenerateTagsJob.perform_once(node_id: @source.id)

    assert_empty records
  end

  def test_a_stamp_removes_the_record_of_its_step_only
    %i[tags entities].each { Failures.record([@source.id], it, HTM::TagError.new('x')) }

    HTM::EnrichmentStamp.mark(@source.id, :tags)

    assert_equal [:entities], records.map(&:first)
  end

  def test_each_job_records_its_step
    jobs = %w[GenerateEmbeddingJob GenerateTagsJob GeneratePropositionsJob GenerateEntitiesJob GenerateRelationshipsJob
              GenerateEmbeddingsBatchJob GenerateTagsBatchJob]

    assert_equal(%i[embedding tags propositions entities relationships embedding tags], jobs.map { Runner.job_class(it)::STEP })
  end

  def test_a_batch_records_the_failure_on_each_failed_node
    nodes = [@source, create_node('second')]
    tag_with { raise HTM::TagError, 'unusable reply' }

    HTM::JobAdapter.enqueue(HTM::Jobs::GenerateTagsBatchJob, node_ids: nodes.map(&:id))

    assert_equal nodes.map(&:id).sort, (Failures.node_ids(:tags) & nodes.map(&:id)).sort
  end

  def test_a_left_out_proposition_is_noted_on_the_stamp
    original = HTM::Models::Node.method(:create_proposition)
    create = lambda do |text, **options|
      text == @texts.first ? raise(HTM::ValidationError, 'too long') : original.call(text, **options)
    end

    HTM::Models::Node.stub(:create_proposition, create) { propose }

    note = @source.refresh.metadata.to_h.dig('enrichment', 'propositions', 'left_out')

    assert_equal [{ 'error' => 'HTM::ValidationError', 'message' => 'too long' }], note
    assert_empty records
  end

  # job.permanent_failures

  def test_log_is_the_default_and_ends_the_job_normally
    tag_with { raise HTM::TagError, 'unusable reply' }

    assert_equal :log, HTM.config.job_permanent_failures
    assert_nil Runner.run(TAGS_JOB, { 'node_id' => @source.id })
  end

  def test_fail_raises_a_permanent_failure_to_the_adapter_without_a_retry
    HTM.config.job.permanent_failures = :fail
    tag_with { raise HTM::TagError, 'unusable reply' }
    enqueue_tags

    error = assert_raises(HTM::Jobs::PermanentFailure) { run_next }

    assert_equal 'HTM::TagError: unusable reply', error.message
    assert_kind_of HTM::TagError, error.cause
    assert_empty waiting
    assert_equal 1, @calls.size
    assert_equal 1, records.size
  end

  def test_fail_reaches_the_queue_from_a_batch
    HTM.config.job.permanent_failures = :fail
    tag_with { raise HTM::TagError, 'unusable reply' }

    assert_raises(HTM::Jobs::PermanentFailure) do
      Runner.run('HTM::Jobs::GenerateTagsBatchJob', { 'node_ids' => [@source.id] })
    end
    assert_equal [[:tags, 'HTM::TagError', 'unusable reply', 1]], records
  end

  def test_fail_does_not_raise_on_a_local_backend
    HTM.config.job.permanent_failures = :fail
    tag_with { raise HTM::TagError, 'unusable reply' }

    HTM::JobAdapter.enqueue(HTM::Jobs::GenerateTagsBatchJob, node_ids: [@source.id])

    assert_equal [[:tags, 'HTM::TagError', 'unusable reply', 1]], records
  end

  def test_the_setting_is_checked
    HTM.config.job.permanent_failures = :sometimes

    assert_raises(Anyway::Config::ValidationError) { HTM.config.validate_config }
  end

  # Queries

  def test_node_ids_lists_the_nodes_a_step_failed_on_and_leaves_out_forgotten_ones
    gone = create_node('gone')
    [@source, gone].each { Failures.record([it.id], :entities, HTM::EntityError.new('x')) }
    gone.soft_delete!

    assert_equal [@source.id], Failures.node_ids(:entities) & [@source.id, gone.id]
    assert_empty Failures.list(node_id: gone.id)
  end

  def test_list_filters_by_step_and_limits
    %i[tags entities].each { Failures.record([@source.id], it, HTM::TagError.new('x')) }

    assert_equal [:tags], Failures.list(node_id: @source.id, step: :tags).map(&:step)
    assert_equal 1, Failures.list(node_id: @source.id, limit: 1).size
  end

  def test_missing_is_the_nodes_neither_stamped_nor_failed
    stamped = create_node('stamped')
    failed = create_node('failed')
    HTM::EnrichmentStamp.mark(stamped.id, :tags)
    Failures.record([failed.id], :tags, HTM::TagError.new('x'))
    mine = [@source.id, stamped.id, failed.id]

    assert_equal [@source.id], Failures.missing(:tags) & mine
    assert_equal mine, Failures.missing(:embedding) & mine
    assert_empty Failures.missing(:tags, created_before: Time.now - 3600) & mine
  end

  def test_missing_leaves_out_propositions_for_steps_they_do_not_run
    propose
    ids = propositions.map(&:id)

    assert_empty Failures.missing(:propositions) & ids
    assert_empty Failures.missing(:entities) & ids
  end

  def test_missing_has_no_answer_for_relationships
    assert_raises(ArgumentError) { Failures.missing(:relationships) }
  end

  # Run again

  def test_enqueue_runs_the_step
    tag_with { [] }

    assert Failures.enqueue(@source.id, :tags)
    assert_includes stamps(@source), 'tags'
  end

  def test_enqueue_of_propositions_needs_the_robot_of_the_node
    refute Failures.enqueue(@source.id, :propositions)

    HTM::Models::RobotNode.create(robot_id: @robot.id, node_id: @source.id)

    jobs = enqueued { Failures.enqueue(@source.id, :propositions) }

    assert_equal [[HTM::Jobs::GeneratePropositionsJob, { node_id: @source.id, robot_id: @robot.id }]], jobs
  end

  def test_run_again_enqueues_each_recorded_step
    Failures.record([@source.id], :tags, HTM::TagError.new('x'))
    tag_with { [] }

    assert_equal 1, Failures.run_again(node_id: @source.id)
    assert_empty records
  end

  def test_run_again_that_fails_again_records_again
    Failures.record([@source.id], :tags, HTM::TagError.new('old'))
    tag_with { raise HTM::TagError, 'new' }

    Failures.run_again(step: :tags, node_id: @source.id)

    assert_equal ['new'], Failures.list(node_id: @source.id).map(&:message)
  end

  # Clearing

  def test_merging_a_node_into_a_duplicate_removes_its_records
    keep = create_node('keep')
    Failures.record([@source.id], :tags, HTM::TagError.new('x'))

    HTM::NodeMerge.fold(keep, [@source], process: :dedup)
    @source.restore!

    assert_empty records
  end

  def test_a_permanent_delete_removes_the_records
    Failures.record([@source.id], :tags, HTM::TagError.new('x'))

    HTM::Forgetting.permanent([@source.id])

    assert_empty HTM.db[:step_failures].where(node_id: @source.id).all
  end

  def test_records_are_read_only_from_their_namespace
    Failures.record([@source.id], :tags, HTM::TagError.new('x'))

    HTM::Namespace.with("#{@prefix}other") do
      assert_empty Failures.list(node_id: @source.id)
      assert_equal 0, Failures.clear(@source.id)
    end
    assert_equal 1, records.size
  end

  # The parts

  def test_active_job_inline_records_the_temporary_failure_it_cannot_retry
    ActiveJob::Base.queue_adapter = :inline
    ActiveJob::Base.logger = Logger.new(IO::NULL)
    tag_with { raise Errno::ECONNREFUSED }

    HTM::Jobs::ActiveJobRunner.perform_later(TAGS_JOB, { 'node_id' => @source.id })

    assert_equal [:tags], records.map(&:first)
  end

  def test_the_first_failure_is_raised_unless_the_queue_would_not_retry_it
    permanent = HTM::Jobs::PermanentFailure.new('p')
    first = RuntimeError.new('first')
    scope = HTM::Jobs::NodeScope

    assert_same first, scope.graver(nil, first)
    assert_same first, scope.graver(permanent, first)
    assert_same first, scope.graver(first, permanent)
  end

  def test_the_last_try_is_the_one_after_all_retries
    refute Runner.last_try?(nil)
    refute Runner.last_try?(Runner::RETRIES)
    assert Runner.last_try?(Runner::RETRIES + 1)
  end

  def test_what_the_stamp_says_of_parts_left_out
    assert_nil Failures.left_out_note([])
    assert_equal({ 'left_out' => [{ 'error' => 'ArgumentError', 'message' => 'no' }] },
                 Failures.left_out_note([ArgumentError.new("no\nmore")]))
  end

  def test_the_steps_a_proposition_does_not_get
    assert Failures.skips_propositions?(:entities, mode: :each)
    assert Failures.skips_propositions?(:tags, mode: :inherit)
    refute Failures.skips_propositions?(:tags, mode: :each)
    refute Failures.skips_propositions?(:embedding, mode: :inherit)
  end

  def test_each_step_has_its_job
    Failures::STEPS.each_key { assert_equal it, Failures.job_for(it.to_s)::STEP }
    assert_raises(ArgumentError) { Failures.job_for(:nothing) }
  end

  private

  def records = Failures.list(node_id: @source.id).map { [it.step, it.error_class, it.message, it.attempts] }

  def enqueue_tags
    ActiveJob::Base.queue_adapter = :test
    ActiveJob::Base.logger = Logger.new(IO::NULL)
    HTM::Jobs::ActiveJobRunner.perform_later(TAGS_JOB, { 'node_id' => @source.id })
  end

  def run_on_active_job
    enqueue_tags
    run_next
  end

  def waiting = ActiveJob::Base.queue_adapter.enqueued_jobs

  def run_next = ActiveJob::Base.execute(waiting.shift.select { |key, _value| key.is_a?(String) })

  def run_next_ignoring_error
    run_next
  rescue HTM::TagError
    nil
  end

  # The [job, params] pairs enqueued while the block ran, none of them run
  def enqueued(&)
    jobs = []
    HTM::JobAdapter.stub(:enqueue, ->(job, **params) { jobs << [job, params] }, &)
    jobs
  end
end
