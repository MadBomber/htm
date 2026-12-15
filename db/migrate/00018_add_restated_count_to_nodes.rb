# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# How many times a memory has been stated.
#
# nodes.restated_count starts at 1 (the statement that created the node)
# and grows by one for every exact repeat (remembering content already
# stored, or a proposition extracted again from another source) and by the
# other node's count when a near-duplicate is merged into it (the
# write-time merge of HTM::NearDuplicate, or the consolidator team). A fact
# said eleven times is 11 whether the wording matched exactly or nearly.
#
# robot_nodes.remember_count stays what it was: exact repeats, per robot.
#
# Backfill: a node takes the sum of its robots' remember_count (the active
# links of an active node, every link of a soft-deleted one), which already
# holds the exact repeats and the counts the consolidator folded together.
class AddRestatedCountToNodes < HTM::Migration
  def up
    alter_table(:nodes) do
      add_column :restated_count, Integer, null: false, default: 1
    end
    run 'ALTER TABLE nodes ADD CONSTRAINT chk_nodes_restated_count CHECK (restated_count >= 1)'
    add_index :nodes, :restated_count, name: :idx_nodes_restated_count

    backfill
    run <<~SQL
      COMMENT ON COLUMN nodes.restated_count IS
        'Times this memory has been stated: 1, plus exact repeats, plus the counts of near-duplicates merged into it'
    SQL
    process_comment('caller, proposition_job, archivist, consolidator, contradiction_detector, dedup')
  end

  def down
    process_comment('caller, proposition_job, archivist, consolidator, contradiction_detector')
    alter_table(:nodes) do
      drop_constraint :chk_nodes_restated_count
      drop_index :restated_count, name: :idx_nodes_restated_count
      drop_column :restated_count
    end
  end

  private

  def process_comment(processes)
    run "COMMENT ON COLUMN node_links.process IS #{db.literal("What made the link: #{processes}")}"
  end

  def backfill
    run <<~SQL
      UPDATE nodes n SET restated_count = counted.total
      FROM (
        SELECT rn.node_id, SUM(rn.remember_count) AS total
        FROM robot_nodes rn
        JOIN nodes m ON m.id = rn.node_id
        WHERE rn.deleted_at IS NULL OR m.deleted_at IS NOT NULL
        GROUP BY rn.node_id
      ) counted
      WHERE counted.node_id = n.id AND counted.total > 1
    SQL
  end
end
