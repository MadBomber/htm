# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# The recall log: which query returned which memories.
#
# One row per HTM#recall, written only while recall_log.enabled is set (it is
# off by default). A row holds the query, the options that narrowed it, the
# robot that asked and the ids of the nodes returned with their scores. No
# memory content is copied: a row points at nodes, it does not repeat them.
#
# node_ids repeats the ids of results as an array so that "which recalls
# returned node N" is one GIN index lookup. It is not a foreign key: a row
# keeps the id of a node that was later deleted for good.
#
# Rows are pruned by count (recall_log.max_rows) and age
# (recall_log.max_age_days) through the primary key and idx_recall_logs_created_at.
class CreateRecallLogs < HTM::Migration
  def up
    create_table(:recall_logs) do
      primary_key :id, type: :Bignum
      Bignum :robot_id
      String :query, text: true, null: false
      String :strategy, text: true, null: false
      column :filters, :jsonb, null: false, default: Sequel.lit("'{}'::jsonb")
      column :results, :jsonb, null: false, default: Sequel.lit("'[]'::jsonb")
      column :node_ids, 'bigint[]', null: false, default: Sequel.lit("'{}'::bigint[]")
      Integer :result_count, null: false, default: 0
      column :created_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
    end

    alter_table(:recall_logs) do
      add_foreign_key [:robot_id], :robots, name: :fk_recall_logs_robot, on_delete: :set_null
    end

    add_index :recall_logs, :created_at, name: :idx_recall_logs_created_at
    add_index :recall_logs, :robot_id, name: :idx_recall_logs_robot
    run 'CREATE INDEX idx_recall_logs_node_ids ON recall_logs USING gin (node_ids)'

    comment
  end

  def down
    drop_table(:recall_logs)
  end

  private

  def comment
    run "COMMENT ON TABLE recall_logs IS 'Which recall returned which nodes (written only while recall_log.enabled is set)'"
    {
      robot_id: 'Robot that recalled (NULL once the robot is deleted)',
      query: 'The topic given to recall, as given',
      strategy: 'Search strategy of the recall: vector, fulltext or hybrid',
      filters: 'The recall options that differed from their defaults (timeframe, limit, metadata, entity filters, ...)',
      results: %q(The nodes returned, in order: [{"id": node id, "score": the strategy's score, "relevance": if scored}]),
      node_ids: 'Ids of the nodes returned, in order (the ids of results, for the GIN index); not a foreign key',
      result_count: 'How many nodes the recall returned',
      created_at: 'When the recall ran'
    }.each { |column, text| run "COMMENT ON COLUMN recall_logs.#{column} IS #{db.literal(text)}" }
  end
end
