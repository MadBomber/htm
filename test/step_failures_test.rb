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
    Failures.record([@source.id], :relationships, Errno::ECONNREFUSED.new)

    HTM::Jobs::GenerateRelationshipsJob.perform(node_id: @source.id)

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

  # Review findings

  def test_missing_refuses_an_unknown_step
    %i[embeddings tag nothing].each { |step| assert_raises(ArgumentError) { Failures.missing(step) } }
  end

  def test_a_failed_rebuild_is_recorded_on_a_stamped_node_and_run_again_redoes_it
    HTM::EnrichmentStamp.mark(@source.id, :entities)
    HTM.config.entity_extractor = ->(*) { raise HTM::EntityError, 'unusable reply' }

    assert_nil HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: @source.id)
    assert_equal [true], Failures.list(node_id: @source.id).map(&:rebuild)

    HTM::Jobs::GenerateEntitiesJob.perform(node_id: @source.id)

    assert_equal [:entities], records.map(&:first), 'a run that extracts nothing keeps the record'

    HTM.config.entity_extractor = ->(*) { (@calls << :extracted) && [] }

    assert_equal 1, Failures.run_again(node_id: @source.id)
    assert_equal [:extracted], @calls
    assert_empty records
  end

  def test_run_again_of_a_rebuild_that_still_fails_keeps_it_a_rebuild
    HTM::EnrichmentStamp.mark(@source.id, :entities)
    HTM.config.entity_extractor = ->(*) { raise HTM::EntityError, 'unusable reply' }
    HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: @source.id)

    Failures.run_again(node_id: @source.id)

    assert_equal [true], Failures.list(node_id: @source.id).map(&:rebuild)
  end

  def test_a_temporary_error_in_a_batch_does_not_replace_another_nodes_permanent_record
    other = create_node('second')
    tag_batch_that_fails(@source => HTM::TagError.new('unusable reply'), other => Errno::ECONNREFUSED.new)

    HTM::JobAdapter.enqueue(HTM::Jobs::GenerateTagsBatchJob, node_ids: [@source.id, other.id])

    assert_equal ['unusable reply'], Failures.list(node_id: @source.id).map(&:message)
    assert_equal ['Tag extraction failed: Connection refused'], Failures.list(node_id: other.id).map(&:message)
  end

  def test_a_node_a_batch_did_not_reach_gets_no_record
    other = create_node('second')
    error = HTM::Jobs::NodeFailures.attach(Errno::ECONNREFUSED.new, { @source.id => Errno::ECONNREFUSED.new })

    Failures.record_job(HTM::Jobs::GenerateTagsBatchJob, { node_ids: [@source.id, other.id] }, error)

    assert_equal [@source.id], Failures.node_ids(:tags) & [@source.id, other.id]
  end

  def test_the_failures_of_every_namespace_of_a_batch_go_with_the_raised_error
    first = HTM::Jobs::NodeFailures.attach(RuntimeError.new('a'), { 1 => RuntimeError.new('a') })
    second = HTM::Jobs::NodeFailures.attach(RuntimeError.new('b'), { 2 => RuntimeError.new('b') })

    assert_equal [1, 2], HTM::Jobs::NodeScope.graver(first, second).node_failures.keys.sort
  end

  def test_no_record_is_written_for_a_step_that_is_done
    HTM::EnrichmentStamp.mark(@source.id, :tags)

    assert_equal 0, Failures.record([@source.id], :tags, HTM::TagError.new('late'))
    assert_empty records
  end

  def test_an_embedded_node_does_not_fail_the_embedding_step
    @source.update(embedding: HTM::SqlBuilder.sanitize_embedding(Array.new(8) { 0.5 }), embedding_dimension: 8)

    assert_equal 0, Failures.record([@source.id], :embedding, HTM::EmbeddingError.new('late'))
  end

  def test_a_job_for_a_forgotten_node_keeps_its_record
    HTM::Models::RobotNode.create(robot_id: @robot.id, node_id: @source.id)
    steps = Failures::STEPS.keys
    steps.each { Failures.record([@source.id], it, HTM::TagError.new('x')) }
    @source.soft_delete!

    steps.each { Failures.job_for(it).perform(**(it == :propositions ? { node_id: @source.id, robot_id: @robot.id } : { node_id: @source.id })) }
    HTM::Jobs::GenerateEntitiesJob.rebuild(node_id: @source.id)
    @source.restore!

    assert_equal steps.sort, records.map(&:first).sort
  end

  def test_the_remember_workflow_records_a_failed_step
    tag_with { raise HTM::TagError, 'unusable reply' }
    htm = HTM.new(robot_name: @prefix)

    node_id = HTM::Workflows::RememberWorkflow.new(htm, concurrency: :threads).call(content: "#{@prefix} in a workflow")

    assert_equal [:tags], Failures.list(node_id:).map(&:step)
  end

  def test_fail_on_active_jobs_inline_adapter_does_not_stop_the_enqueuer
    HTM.config.job.permanent_failures = :fail
    HTM.config.job.backend = :active_job
    ActiveJob::Base.queue_adapter = :inline
    ActiveJob::Base.logger = Logger.new(IO::NULL)
    tag_with { raise HTM::TagError, 'unusable reply' }
    nodes = [@source, create_node('second')]

    nodes.each { HTM::JobAdapter.enqueue(HTM::Jobs::GenerateTagsJob, node_id: it.id) }

    assert_equal 2, @calls.size
    assert_equal nodes.map(&:id).sort, (Failures.node_ids(:tags) & nodes.map(&:id)).sort
  end

  # Direct

  def test_give_up_raises_only_when_the_setting_is_fail
    error = HTM::TagError.new('x')

    assert_nil HTM::Jobs::Failure.give_up(error)
    HTM.config.job.permanent_failures = :fail
    raised = assert_raises(HTM::Jobs::PermanentFailure) { HTM::Jobs::Failure.give_up(error) }

    assert_same error, raised.cause
    assert_same raised, assert_raises(HTM::Jobs::PermanentFailure) { HTM::Jobs::Failure.give_up(raised) }
  end

  def test_failed_records_a_temporary_failure_on_the_last_try_only
    params = { node_id: @source.id }
    job = HTM::Jobs::GenerateTagsJob
    error = Errno::ECONNREFUSED.new

    assert_raises(Errno::ECONNREFUSED) { Runner.failed(job, params, error, number: 1) }
    assert_empty records
    assert_raises(Errno::ECONNREFUSED) { Runner.failed(job, params, error, number: Runner::RETRIES + 1) }
    assert_equal [Runner::RETRIES + 1], records.map(&:last)
  end

  def test_failed_records_a_permanent_failure_at_once
    assert_nil Runner.failed(HTM::Jobs::GenerateTagsJob, { node_id: @source.id }, HTM::TagError.new('x'), number: 2)
    assert_equal [2], records.map(&:last)
  end

  def test_not_done_tells_the_nodes_a_step_is_still_to_be_done_on
    stamped = create_node('stamped')
    HTM::EnrichmentStamp.mark(stamped.id, :tags)
    ids = [@source.id, stamped.id]

    assert_equal [@source.id], HTM.db[:nodes].where(id: ids).where(Failures.not_done(:tags)).select_map(:id)
    assert_equal ids, HTM.db[:nodes].where(id: ids).where(Failures.not_done(:embedding)).order(:id).select_map(:id)
  end

  def test_without_leaves_out_the_failed
    failed = create_node('failed')
    Failures.record([failed.id], :tags, HTM::TagError.new('x'))
    nodes = HTM::Models::Node.where(id: [@source.id, failed.id])

    assert_equal [@source.id], Failures.without(nodes, :tags).select_map(HTM::Models::Node::ID)
  end

  def test_the_propositions_job_is_run_for_the_first_robot_of_the_node
    assert_nil Failures.proposition_params(@source.id)

    HTM::Models::RobotNode.create(robot_id: @robot.id, node_id: @source.id)

    assert_equal({ node_id: @source.id, robot_id: @robot.id }, Failures.proposition_params(@source.id))
  end

  def test_upsert_replaces_and_visible_reads_back
    row = { node_id: @source.id, step: 'tags', error_class: 'A', message: 'm', attempts: 1, failed_at: Time.now, rebuild: false }
    Failures.upsert([row])

    assert_equal 1, Failures.upsert([row.merge(error_class: 'B')])
    found = Failures.visible.where(node_id: @source.id).all

    assert_equal(['B'], found.map { it[:error_class] })
    assert_equal :tags, Failures.to_record(found.first).step
  end

  def test_succeeded_removes_the_record_of_an_active_node_only
    Failures.record([@source.id], :tags, HTM::TagError.new('x'))
    @source.soft_delete!

    assert_equal 0, Failures.succeeded(@source.id, :tags)
    @source.restore!

    assert_equal 1, Failures.succeeded(@source.id, :tags)
  end

  private

  # Fails the tag call of a batch as a whole, then each node's own with its error
  def tag_batch_that_fails(errors)
    replies = errors.to_h { |node, error| [node.content, error] }
    HTM.config.tag_extractor = JobRerunSupport::Batching.new([], ->(text) { raise replies.fetch(text) },
                                                             ->(_texts) { raise HTM::TagError, 'unusable reply' })
  end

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
