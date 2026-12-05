# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# How each memory is known.
#
# nodes.epistemic_status says where a node's content came from:
#
# - asserted:   stated directly by the user or an authoritative source
# - extracted:  copied out of a source with no new claim (propositions, file chunks)
# - inferred:   concluded from other nodes (digests, rewritten merges, a robot's conclusion)
# - hypothesis: recorded explicitly as unconfirmed
#
# nodes.confidence is an optional 0.0-1.0 rating. The nodes a non-asserted
# node rests on are its derived_from links; node_links.process names what
# made the link (caller, proposition_job, archivist, consolidator,
# contradiction_detector). Two new link kinds record judgments about
# asserted nodes: confirms (evidence -> a node it upgraded to asserted,
# keeping the node's prior_status) and contradicts (two nodes that conflict
# and were both kept).
#
# Backfill: metadata.is_proposition and file chunks become extracted (the
# is_proposition key is removed); archive digests and merge-rewritten nodes
# become inferred, and digests gain derived_from links to what they archive.
class AddEpistemicStatus < HTM::Migration
  STATUSES  = %w[asserted extracted inferred hypothesis].freeze
  OLD_KINDS = %w[supersedes merged_into archived_into derived_from refers_to].freeze
  KINDS     = (OLD_KINDS + %w[confirms contradicts]).freeze

  def up
    alter_table(:nodes) do
      add_column :epistemic_status, String, null: false, default: 'asserted'
      add_column :confidence, :real
    end
    run "ALTER TABLE nodes ADD CONSTRAINT chk_nodes_epistemic_status CHECK (epistemic_status IN (#{quoted(STATUSES)}))"
    run 'ALTER TABLE nodes ADD CONSTRAINT chk_nodes_confidence CHECK (confidence IS NULL OR (confidence >= 0 AND confidence <= 1))'
    add_index :nodes, :epistemic_status, name: :idx_nodes_epistemic_status

    alter_table(:node_links) do
      add_column :process, String
      add_column :prior_status, String
    end
    replace_kind_check(KINDS)

    backfill
    comment
  end

  def down
    run "DELETE FROM node_links WHERE kind IN ('confirms', 'contradicts')"
    run "DELETE FROM node_links WHERE kind = 'derived_from' AND process = 'archivist'"
    replace_kind_check(OLD_KINDS)
    run <<~SQL
      UPDATE nodes SET metadata = COALESCE(metadata, '{}'::jsonb) || '{"is_proposition": true}'::jsonb
      WHERE epistemic_status = 'extracted' AND source_id IS NULL
    SQL
    alter_table(:node_links) do
      drop_column :process
      drop_column :prior_status
    end
    alter_table(:nodes) do
      drop_constraint :chk_nodes_epistemic_status
      drop_constraint :chk_nodes_confidence
      drop_column :epistemic_status
      drop_column :confidence
    end
  end

  private

  def quoted(values) = values.map { db.literal(it) }.join(', ')

  def replace_kind_check(kinds)
    run 'ALTER TABLE node_links DROP CONSTRAINT IF EXISTS chk_node_links_kind'
    run "ALTER TABLE node_links ADD CONSTRAINT chk_node_links_kind CHECK (kind IN (#{quoted(kinds)}))"
  end

  def backfill
    run <<~SQL
      UPDATE nodes SET epistemic_status = 'extracted'
      WHERE source_id IS NOT NULL OR metadata->>'is_proposition' = 'true'
    SQL
    run "UPDATE nodes SET metadata = metadata - 'is_proposition' WHERE metadata ? 'is_proposition'"
    run "UPDATE node_links SET process = 'proposition_job' WHERE kind = 'derived_from'"
    run <<~SQL
      UPDATE nodes SET epistemic_status = 'inferred'
      WHERE id IN (SELECT to_node_id FROM node_links WHERE kind = 'archived_into')
         OR id IN (SELECT from_node_id FROM node_links WHERE kind = 'supersedes' AND reason = 'rewritten by merge')
    SQL
    run <<~SQL
      INSERT INTO node_links (from_node_id, to_node_id, kind, process, robot_id, created_at)
      SELECT to_node_id, from_node_id, 'derived_from', 'archivist', robot_id, created_at
      FROM node_links WHERE kind = 'archived_into'
      ON CONFLICT DO NOTHING
    SQL
  end

  def comment
    {
      'nodes.epistemic_status' => 'How the content is known: asserted, extracted, inferred or hypothesis',
      'nodes.confidence' => 'Optional confidence in the content, 0.0 to 1.0 (NULL when unrated)',
      'node_links.process' => 'What made the link: caller, proposition_job, archivist, consolidator, contradiction_detector',
      'node_links.prior_status' => "For confirms: the node's epistemic_status before it was confirmed"
    }.each { |column, text| run "COMMENT ON COLUMN #{column} IS #{db.literal(text)}" }
    run <<~SQL
      COMMENT ON COLUMN node_links.kind IS
        'supersedes, merged_into, archived_into, derived_from, refers_to, confirms or contradicts'
    SQL
  end
end
