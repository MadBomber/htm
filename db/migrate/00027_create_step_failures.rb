# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# A record of each enrichment step that failed for good on a node
# (HTM::StepFailures): one row per node and step, removed by a later
# success. The rows of a permanently deleted node go with it.
class CreateStepFailures < HTM::Migration
  def up
    create_step_failures
    comment
  end

  def down
    drop_table(:step_failures)
  end

  private

  def create_step_failures
    create_table(:step_failures) do
      primary_key :id, type: :Bignum
      foreign_key :node_id, :nodes, type: :Bignum, null: false, on_delete: :cascade,
                                    foreign_key_constraint_name: :fk_step_failures_node
      String :step, text: true, null: false
      String :error_class, text: true, null: false
      String :message, text: true, null: false, default: ''
      Integer :attempts, null: false, default: 1
      column :failed_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
      TrueClass :rebuild, null: false, default: false
    end

    add_index :step_failures, %i[node_id step], unique: true, name: :idx_step_failures_node_step
    add_index :step_failures, %i[step node_id], name: :idx_step_failures_step
  end

  def comment
    table = 'Enrichment steps that failed for good, one row per node and step; a later success removes the row'
    run "COMMENT ON TABLE step_failures IS #{db.literal(table)}"
    {
      step: 'embedding, tags, propositions, entities or relationships',
      error_class: 'Class of the error the last run raised',
      message: "First line of the error's message",
      attempts: 'Runs of the job, when the queue counts them',
      rebuild: 'The failure was of a rebuild of the step, so running it again rebuilds'
    }.each { |column, text| run "COMMENT ON COLUMN step_failures.#{column} IS #{db.literal(text)}" }
  end
end
