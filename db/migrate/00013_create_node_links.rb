# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# Node history as first-class links.
#
# A node_links row says one node relates to another through a change in
# memory, read from_node_id KIND to_node_id:
#
# - supersedes:    the newer state replaces the older one (to_node_id is retired)
# - merged_into:   a duplicate was folded into the kept node
# - archived_into: a cold node was replaced by a digest
# - derived_from:  a proposition was extracted from its source node
# - refers_to:     a node mentions another
#
# The links were JSONB keys on nodes.metadata (supersedes, superseded_by,
# superseded_reason, merged_into, archived_into, digest_of, source_node_id);
# they are copied here and removed from the metadata.
#
# content_hash becomes unique among active nodes only, so a state retired by
# a transition can be stated again word for word as a new node (A, not A, A).
class CreateNodeLinks < HTM::Migration
  KINDS       = %w[supersedes merged_into archived_into derived_from refers_to].freeze
  TRANSITIONS = %w[removed restored changed].freeze
  LINK_KEYS   = %w[supersedes superseded_by superseded_reason merged_into archived_into digest_of source_node_id].freeze

  def up
    create_table(:node_links) do
      primary_key :id, type: :Bignum
      Bignum :from_node_id, null: false
      Bignum :to_node_id, null: false
      String :kind, null: false
      String :transition
      String :reason
      Bignum :robot_id
      column :created_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
    end

    alter_table(:node_links) do
      add_foreign_key [:from_node_id], :nodes, name: :fk_node_links_from, on_delete: :cascade
      add_foreign_key [:to_node_id], :nodes, name: :fk_node_links_to, on_delete: :cascade
      add_foreign_key [:robot_id], :robots, name: :fk_node_links_robot, on_delete: :set_null
    end

    add_constraints
    add_index :node_links, %i[from_node_id to_node_id kind], unique: true, name: :idx_node_links_unique
    add_index :node_links, %i[to_node_id kind], name: :idx_node_links_to
    add_index :node_links, :kind, name: :idx_node_links_kind

    backfill
    keys = "ARRAY[#{quoted(LINK_KEYS)}]::text[]"
    run "UPDATE nodes SET metadata = metadata - #{keys} WHERE metadata ?| #{keys}"

    run 'DROP INDEX IF EXISTS idx_nodes_content_hash_unique'
    run 'CREATE UNIQUE INDEX idx_nodes_content_hash_unique ON nodes (content_hash) WHERE deleted_at IS NULL'

    comment
  end

  def down
    restore_metadata
    run 'DROP INDEX IF EXISTS idx_nodes_content_hash_unique'
    run 'CREATE UNIQUE INDEX idx_nodes_content_hash_unique ON nodes (content_hash)'
    drop_table(:node_links)
  end

  private

  def add_constraints
    run "ALTER TABLE node_links ADD CONSTRAINT chk_node_links_kind CHECK (kind IN (#{quoted(KINDS)}))"
    run <<~SQL
      ALTER TABLE node_links ADD CONSTRAINT chk_node_links_transition
        CHECK (transition IS NULL OR transition IN (#{quoted(TRANSITIONS)}))
    SQL
    run 'ALTER TABLE node_links ADD CONSTRAINT chk_node_links_no_self_loop CHECK (from_node_id <> to_node_id)'
  end

  def quoted(values) = values.map { db.literal(it) }.join(', ')

  # Copies the JSONB link keys into rows; ids that name no node are dropped
  def backfill
    {
      supersedes: <<~SQL,
        SELECT (n.metadata->>'superseded_by')::bigint, n.id, n.metadata->>'superseded_reason'
        FROM nodes n WHERE n.metadata->>'superseded_by' ~ '^[0-9]+$'
        UNION
        SELECT n.id, old.value::bigint, NULL
        FROM nodes n, jsonb_array_elements_text(n.metadata->'supersedes') old
        WHERE jsonb_typeof(n.metadata->'supersedes') = 'array' AND old.value ~ '^[0-9]+$'
      SQL
      merged_into: <<~SQL,
        SELECT n.id, (n.metadata->>'merged_into')::bigint, NULL
        FROM nodes n WHERE n.metadata->>'merged_into' ~ '^[0-9]+$'
      SQL
      archived_into: <<~SQL,
        SELECT n.id, (n.metadata->>'archived_into')::bigint, NULL
        FROM nodes n WHERE n.metadata->>'archived_into' ~ '^[0-9]+$'
        UNION
        SELECT old.value::bigint, n.id, NULL
        FROM nodes n, jsonb_array_elements_text(n.metadata->'digest_of') old
        WHERE jsonb_typeof(n.metadata->'digest_of') = 'array' AND old.value ~ '^[0-9]+$'
      SQL
      derived_from: <<~SQL
        SELECT n.id, (n.metadata->>'source_node_id')::bigint, NULL
        FROM nodes n WHERE n.metadata->>'source_node_id' ~ '^[0-9]+$'
      SQL
    }.each { |kind, select| copy_links(kind, select) }
  end

  def copy_links(kind, select)
    run <<~SQL
      INSERT INTO node_links (from_node_id, to_node_id, kind, reason)
      SELECT DISTINCT ON (l.from_id, l.to_id) l.from_id, l.to_id, #{db.literal(kind.to_s)}, l.reason
      FROM (#{select}) AS l(from_id, to_id, reason)
      JOIN nodes f ON f.id = l.from_id
      JOIN nodes t ON t.id = l.to_id
      WHERE l.from_id <> l.to_id
      ORDER BY l.from_id, l.to_id, l.reason NULLS LAST
      ON CONFLICT DO NOTHING
    SQL
  end

  # Writes the links back as the JSONB keys they replaced
  def restore_metadata
    {
      "jsonb_build_object('superseded_by', l.from_node_id, 'superseded_reason', l.reason)" => %w[supersedes to_node_id],
      "jsonb_build_object('merged_into', l.to_node_id)" => %w[merged_into from_node_id],
      "jsonb_build_object('archived_into', l.to_node_id)" => %w[archived_into from_node_id],
      "jsonb_build_object('source_node_id', l.to_node_id)" => %w[derived_from from_node_id]
    }.each do |json, (kind, column)|
      run <<~SQL
        UPDATE nodes n SET metadata = COALESCE(n.metadata, '{}'::jsonb) || jsonb_strip_nulls(#{json})
        FROM node_links l WHERE l.kind = '#{kind}' AND n.id = l.#{column}
      SQL
    end
    { supersedes: %w[supersedes from_node_id to_node_id], digest_of: %w[archived_into to_node_id from_node_id] }
      .each do |key, (kind, owner, member)|
        run <<~SQL
          UPDATE nodes n SET metadata = COALESCE(n.metadata, '{}'::jsonb) || jsonb_build_object('#{key}', l.ids)
          FROM (SELECT #{owner} AS id, jsonb_agg(#{member} ORDER BY #{member}) AS ids
                FROM node_links WHERE kind = '#{kind}' GROUP BY #{owner}) l
          WHERE n.id = l.id
        SQL
      end
  end

  def comment
    run "COMMENT ON TABLE node_links IS 'How nodes replace, absorb and derive from one another: the history behind HTM#timeline'"
    {
      from_node_id: 'Node the link starts at (the newer state for supersedes; the retired node for merged_into/archived_into)',
      to_node_id: 'Node the link points to',
      kind: 'supersedes, merged_into, archived_into, derived_from or refers_to',
      transition: 'For supersedes: removed, restored or changed (NULL when unknown)',
      reason: 'Why the change was made',
      robot_id: 'Robot that recorded the link (NULL when unknown)'
    }.each { |column, text| run "COMMENT ON COLUMN node_links.#{column} IS #{db.literal(text)}" }
  end
end
