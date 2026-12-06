# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# Named entities: who and what each memory is about.
#
# - entities:       one row per real-world thing (a person, an organization,
#                   a place, ...), under its canonical name
# - entity_aliases: other spellings of an entity ("Dr. Chen" for "Alice Chen")
# - node_entities:  mentions; which node names which entity, as which text
#
# Merging is reversible. A merged entity keeps its row, its aliases and its
# node_entities rows and only gains merged_into_id; the entity that stands for
# it is found by following merged_into_id to the end of the chain. Clearing
# merged_into_id undoes the merge.
#
# Nothing here is counted or dated: how often and when an entity was
# mentioned is read from node_entities joined to the active nodes, so a
# soft-deleted node drops out of every entity lookup and returns on restore.
class CreateEntities < HTM::Migration
  def up
    create_entities
    create_entity_aliases
    create_node_entities
    comment
  end

  def down
    drop_table(:node_entities)
    drop_table(:entity_aliases)
    drop_table(:entities)
  end

  private

  def create_entities
    create_table(:entities) do
      primary_key :id, type: :Bignum
      String :name, text: true, null: false
      String :entity_type, text: true, null: false
      String :description, text: true
      column :metadata, :jsonb, null: false, default: Sequel.lit("'{}'::jsonb")
      Bignum :merged_into_id
      column :created_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
      column :updated_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
      column :deleted_at, :timestamptz
    end

    alter_table(:entities) do
      add_foreign_key [:merged_into_id], :entities, name: :fk_entities_merged_into, on_delete: :set_null
    end

    run 'ALTER TABLE entities ADD CONSTRAINT chk_entities_not_merged_into_self CHECK (merged_into_id <> id)'
    run <<~SQL
      CREATE UNIQUE INDEX idx_entities_type_name_unique ON entities (entity_type, lower(name))
      WHERE deleted_at IS NULL AND merged_into_id IS NULL
    SQL
    run 'CREATE INDEX idx_entities_type_lower_name ON entities (entity_type, lower(name))'
    run 'CREATE INDEX idx_entities_name_trgm ON entities USING gin (name gin_trgm_ops)'
    add_index :entities, :merged_into_id, name: :idx_entities_merged_into, where: Sequel.~(merged_into_id: nil)
  end

  def create_entity_aliases
    create_table(:entity_aliases) do
      primary_key :id, type: :Bignum
      Bignum :entity_id, null: false
      String :alias, text: true, null: false
    end

    alter_table(:entity_aliases) do
      add_foreign_key [:entity_id], :entities, name: :fk_entity_aliases_entity, on_delete: :cascade
    end

    run 'CREATE UNIQUE INDEX idx_entity_aliases_unique ON entity_aliases (entity_id, lower(alias))'
    run 'CREATE INDEX idx_entity_aliases_lower_alias ON entity_aliases (lower(alias))'
    run 'CREATE INDEX idx_entity_aliases_alias_trgm ON entity_aliases USING gin (alias gin_trgm_ops)'
  end

  def create_node_entities
    create_table(:node_entities) do
      primary_key :id, type: :Bignum
      Bignum :node_id, null: false
      Bignum :entity_id, null: false
      String :surface_text, text: true, null: false
      String :role, text: true
      Integer :start_offset
      Integer :end_offset
      column :confidence, :real
      column :created_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
    end

    alter_table(:node_entities) do
      add_foreign_key [:node_id], :nodes, name: :fk_node_entities_node, on_delete: :cascade
      add_foreign_key [:entity_id], :entities, name: :fk_node_entities_entity, on_delete: :cascade
    end

    run <<~SQL
      ALTER TABLE node_entities ADD CONSTRAINT chk_node_entities_confidence
        CHECK (confidence IS NULL OR (confidence >= 0 AND confidence <= 1))
    SQL
    add_index :node_entities, %i[node_id entity_id surface_text], unique: true, name: :idx_node_entities_unique
    add_index :node_entities, %i[entity_id node_id], name: :idx_node_entities_entity
    add_index :node_entities, :node_id, name: :idx_node_entities_node
  end

  def comment
    comment_tables
    comment_columns(
      'entities.name' => 'Canonical name of the entity',
      'entities.entity_type' => 'Kind of thing: person, organization, location, product, event or a configured custom type',
      'entities.description' => 'Optional short summary of the entity',
      'entities.metadata' => 'Arbitrary key-value data about the entity',
      'entities.merged_into_id' => 'Entity this one was merged into (NULL when it stands for itself); clear it to undo the merge',
      'entities.deleted_at' => 'Soft delete timestamp (NULL when active)',
      'entity_aliases.entity_id' => 'Entity the alias names',
      'entity_aliases.alias' => 'Another spelling of the entity, unique per entity regardless of case',
      'node_entities.node_id' => 'Node that mentions the entity',
      'node_entities.entity_id' => 'Entity as resolved when the mention was written; never rewritten by a merge',
      'node_entities.surface_text' => 'The entity as written in the node',
      'node_entities.role' => 'Optional part the entity plays in the node (subject, object, location, ...)',
      'node_entities.start_offset' => 'Character offset in nodes.content where surface_text starts (NULL when not found)',
      'node_entities.end_offset' => 'Character offset just past surface_text (NULL when not found)',
      'node_entities.confidence' => 'Optional confidence in the mention, 0.0 to 1.0 (NULL when unrated)'
    )
  end

  def comment_tables
    {
      entities: 'Named entities (people, organizations, places, ...): one row per real-world thing',
      entity_aliases: 'Alternate spellings of an entity',
      node_entities: 'Mentions: which node names which entity, and where in its content'
    }.each { |table, text| run "COMMENT ON TABLE #{table} IS #{db.literal(text)}" }
  end

  def comment_columns(comments)
    comments.each { |column, text| run "COMMENT ON COLUMN #{column} IS #{db.literal(text)}" }
  end
end
