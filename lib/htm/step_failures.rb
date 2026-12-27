# frozen_string_literal: true

require_relative 'enrichment_stamp'
require_relative 'namespace'

class HTM
  # The enrichment steps that failed for good: one record per node and step
  # in the step_failures table, written when a job ends on a permanent
  # failure, or on a temporary one after its last try. A later success of
  # the step on the node removes it. A step that is done on a node (stamped,
  # or embedded) has not failed on it, whatever a late run of its job does;
  # a rebuild of a done step can.
  #
  # Every query and .clear keep to the current namespace (HTM::Namespace),
  # and the queries leave out forgotten nodes.
  #
  # @example What failed, and running it again
  #   HTM::StepFailures.list(node_id: 42)
  #   HTM::StepFailures.node_ids(:tags)
  #   HTM::StepFailures.run_again(step: :tags)
  #
  # @example A sweeper for steps that never ran, or whose job was lost
  #   HTM::StepFailures.missing(:embedding, created_before: Time.now - 3600)
  #                    .each { HTM::StepFailures.enqueue(it, :embedding) }
  #
  module StepFailures
    # One record
    Record = Data.define(:node_id, :step, :error_class, :message, :attempts, :failed_at, :rebuild)

    # Step => the HTM::Jobs class that runs it for one node
    STEPS = {
      embedding: 'GenerateEmbeddingJob',
      tags: 'GenerateTagsJob',
      propositions: 'GeneratePropositionsJob',
      entities: 'GenerateEntitiesJob',
      relationships: 'GenerateRelationshipsJob'
    }.freeze

    # Steps a proposition never gets (it takes its source's entities)
    SOURCE_STEPS = %i[propositions entities].freeze

    # Longest error message kept, in characters
    MAX_MESSAGE = 500

    module_function

    # Records that +step+ failed on the nodes, replacing an earlier record.
    # It never raises, so that a database that is down does not hide the
    # failure being recorded.
    #
    # @param node_ids [Array<Integer>] ids that name no node, or one the step
    #   is done on, are skipped
    # @param step [Symbol, String]
    # @param error [StandardError]
    # @param attempts [Integer] how often the step was run
    # @param rebuild [Boolean] a rebuild failed, which counts on a done step too
    # @return [Integer] records written
    def record(node_ids, step, error, attempts: 1, rebuild: false)
      values = { step: step.to_s, error_class: error.class.name.to_s, message: first_line(error.message),
                 attempts:, failed_at: Time.now, rebuild: }
      db = HTM.db
      nodes = db[:nodes].where(id: node_ids)
      nodes = nodes.where(not_done(step.to_sym)) unless rebuild
      # The lock holds off a stamp until the record is written, which the
      # stamp then removes (HTM::EnrichmentStamp.mark)
      db.transaction { upsert(nodes.for_share.select_map(:id).map { { node_id: it, **values } }) }
    rescue StandardError => e
      HTM.logger.error "StepFailures: could not record the #{step} step of nodes #{node_ids.join(', ')}: #{e.message}"
      0
    end

    # Records the failure of a job run, on each node it was run for. An
    # error of a batch that says which nodes it failed on
    # (HTM::Jobs::NodeFailures) is recorded on those, each with its own.
    # A job without a STEP is ignored, and so is
    # HTM::Jobs::PermanentFailure, which stands for failures recorded already.
    #
    # @param job [Module] the HTM job
    # @param params [Hash] its arguments: node_id: or node_ids:
    # @return [Integer] records written
    def record_job(job, params, error, attempts: 1)
      return 0 if error.is_a?(HTM::Jobs::PermanentFailure) || !job.const_defined?(:STEP, false)

      each_failure(params, error).sum { |ids, own| record(ids, job::STEP, own, attempts:, rebuild: params.fetch(:rebuild, false)) }
    rescue StandardError => e
      HTM.logger.error "StepFailures: could not record the failure of #{job}: #{e.message}"
      0
    end

    # Removes the record of a step that ran and succeeded. A forgotten node's
    # stays: its job found nothing to run on.
    #
    # @param node_id [Integer, Array<Integer>]
    # @param step [Symbol, String]
    # @param rebuild [Boolean] false to keep the record of a failed rebuild,
    #   which a run that did not redo the work says nothing about
    # @return [Integer] records removed
    def succeeded(node_id, step, rebuild: true)
      active = HTM::EnrichmentStamp.own_nodes(node_id).where(deleted_at: nil).select(:id)
      HTM.db[:step_failures].where(node_id: active, step: step.to_s, rebuild: [false, rebuild]).delete
    end

    # Removes the records of a node
    #
    # @param node_id [Integer, Array<Integer>]
    # @param step [Symbol, String, nil] one step only
    # @return [Integer] records removed
    def clear(node_id, step = nil)
      rows = HTM.db[:step_failures].where(node_id: HTM::EnrichmentStamp.own_nodes(node_id).select(:id))
      rows = rows.where(step: step.to_s) if step
      rows.delete
    end

    # @param node_id [Integer, nil] the failures of one node
    # @param step [Symbol, String, nil] the failures of one step
    # @param limit [Integer, nil]
    # @return [Array<Record>] newest first
    def list(node_id: nil, step: nil, limit: nil)
      rows = visible.order(Sequel.desc(:failed_at), Sequel.desc(:id))
      rows = rows.where(node_id:) if node_id
      rows = rows.where(step: step.to_s) if step
      rows.limit(limit).all.map { to_record(it) }
    end

    # @param step [Symbol, String]
    # @return [Array<Integer>] the nodes the step failed on, by id
    def node_ids(step) = visible.where(step: step.to_s).order(:node_id).select_map(:node_id)

    # The nodes a step has neither stamped nor failed on: never run, waiting
    # in a queue, or lost. A node's embedding counts as its stamp.
    # Propositions are left out of the steps they do not get.
    #
    # @param step [Symbol, String] any step but :relationships, which leaves no stamp
    # @param created_before [Time, nil] leave out newer nodes, whose jobs may be waiting
    # @param limit [Integer, nil]
    # @return [Array<Integer>] by id
    # @raise [ArgumentError] for an unknown step, and for :relationships
    def missing(step, created_before: nil, limit: nil)
      step = step.to_sym
      job_for(step)
      raise ArgumentError, "Steps with a stamp: #{(STEPS.keys - [:relationships]).join(', ')}" if step == :relationships

      nodes = without(HTM::Models::Node.dataset, step)
      nodes = nodes.where(Sequel[:nodes][:created_at] < created_before) if created_before
      id = HTM::Models::Node::ID
      nodes.order(id).limit(limit).select_map(id)
    end

    # Enqueues one step for one node
    #
    # @param node_id [Integer]
    # @param step [Symbol, String]
    # @param rebuild [Boolean] redo a step that is done (entities only)
    # @return [Symbol, nil] the step; nil when the node is gone, or the
    #   propositions step has no robot to store them for
    # @raise [ArgumentError] for an unknown step
    def enqueue(node_id, step, rebuild: false)
      step = step.to_sym
      job = job_for(step)
      return unless HTM::Models::Node.first(id: node_id)

      params = step == :propositions ? proposition_params(node_id) : { node_id: }
      return unless params

      HTM::JobAdapter.enqueue(job, **params, **(rebuild ? { rebuild: } : {}))
      step
    end

    # Enqueues the failed steps again, a failed rebuild as a rebuild. A record
    # stays until its step succeeds; failing again replaces it.
    #
    # @param node_id [Integer, nil] of one node only
    # @param step [Symbol, String, nil] of one step only
    # @return [Integer] steps enqueued
    def run_again(node_id: nil, step: nil)
      list(node_id:, step:).count { enqueue(it.node_id, it.step, rebuild: it.rebuild) }
    end

    # What the stamp of a step says of the parts it had to leave out, as
    # the propositions step does with a proposition that cannot be stored
    #
    # @param errors [Array<StandardError>] one for each part
    # @return [Hash, nil] nil when nothing was left out
    def left_out_note(errors)
      return if errors.empty?

      { 'left_out' => errors.map { { 'error' => it.class.name, 'message' => first_line(it.message) } } }
    end

    # @param message [String]
    # @return [String] its first line, at most MAX_MESSAGE characters
    def first_line(message) = message.to_s.scrub.delete("\0").lines.first.to_s.strip[0, MAX_MESSAGE]

    # @return [Class] the job that runs +step+
    # @raise [ArgumentError] for an unknown step
    def job_for(step)
      name = STEPS.fetch(step.to_sym) { raise ArgumentError, "Unknown step: #{step}. Steps: #{STEPS.keys.join(', ')}" }
      HTM::Jobs.const_get(name)
    end

    # @return [Hash, nil] what the propositions job is run with: the first
    #   robot that remembered the node owns them
    def proposition_params(node_id)
      robot_id = HTM::Models::RobotNode.where(node_id:).order(:id).get(:robot_id)
      robot_id && { node_id:, robot_id: }
    end

    # @param nodes [Sequel::Dataset] of HTM::Models::Node
    # @return [Sequel::Dataset] those +step+ applies to, is not done on and has not failed on
    def without(nodes, step)
      failed = HTM.db[:step_failures].where(step: step.to_s).select(:node_id)
      rest = nodes.where(not_done(step)).exclude(Sequel[:nodes][:id] => failed)
      skips_propositions?(step) ? rest.not_extracted_propositions : rest
    end

    # @return [Boolean] whether a proposition never runs +step+
    def skips_propositions?(step, mode: HTM.config.proposition_tag_mode)
      SOURCE_STEPS.include?(step) || (step == :tags && mode == :inherit)
    end

    # @return [Object] SQL condition: +step+ has not been done on the node
    def not_done(step)
      step == :embedding ? { Sequel[:nodes][:embedding] => nil } : Sequel.~(HTM::EnrichmentStamp.stamped(step))
    end

    # @param params [Hash] a job's arguments
    # @param error [StandardError] what it raised
    # @return [Array<Array(Array<Integer>, StandardError)>] node ids and the
    #   error each set of them failed with
    def each_failure(params, error)
      case params
      in { node_id: } then [[[node_id], error]]
      in { node_ids: } if error.is_a?(HTM::Jobs::NodeFailures)
        error.node_failures.slice(*node_ids).map { |node_id, own| [[node_id], own] }
      in { node_ids: } then [[node_ids, error]]
      end
    end

    # @return [Integer] rows written
    def upsert(rows)
      excluded = Sequel[:excluded]
      update = %i[error_class message attempts failed_at rebuild].to_h { [it, excluded[it]] }
      HTM.db[:step_failures].insert_conflict(target: %i[node_id step], update:).multi_insert(rows)
      rows.size
    end

    # @return [Sequel::Dataset] the records of active nodes in the namespace
    def visible = HTM.db[:step_failures].where(node_id: HTM::Models::Node.dataset.select(Sequel[:nodes][:id]))

    # @param row [Hash]
    # @return [Record]
    def to_record(row) = Record.new(**row.slice(*Record.members), step: row[:step].to_sym)
  end
end
