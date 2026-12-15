# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# Profiles: a short, capped list of durable statements about one entity,
# placed ahead of recalled memories in a robot's context.
#
# - profile_entries: one statement of one kind (identity, attribute,
#                    relationship, instruction) about one entity, with the
#                    ids of the nodes it came from and the robot that wrote it
#
# The kind and the limits (entries per profile, characters per entry) are
# checked in code (HTM::Profile), not here: they are settings.
#
# An entry is never rewritten by an entity merge: it stays on the entity it
# was written for, and a profile is read over the entity's family, so
# clearing entities.merged_into_id gives every entity its entries back.
#
# source_node_ids is an array without a foreign key, so a soft-deleted node
# stays cited and the entry is supported again when the node is restored.
# The profile_entries_node_purged trigger keeps the array true when a node
# is permanently deleted: the id is taken out, and an entry left with no
# source is deleted with it.
class CreateProfileEntries < HTM::Migration
  def up
    create_profile_entries
    create_purge_trigger
    comment
  end

  def down
    run 'DROP TRIGGER IF EXISTS profile_entries_node_purged ON nodes'
    run 'DROP FUNCTION IF EXISTS profile_entries_node_purged()'
    drop_table(:profile_entries)
  end

  private

  def create_profile_entries
    create_table(:profile_entries) do
      primary_key :id, type: :Bignum
      Bignum :entity_id, null: false
      String :kind, text: true, null: false
      String :content, text: true, null: false
      column :source_node_ids, 'bigint[]', null: false, default: Sequel.lit("'{}'::bigint[]")
      Bignum :robot_id
      column :created_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
      column :updated_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
      column :deleted_at, :timestamptz
    end

    alter_table(:profile_entries) do
      add_foreign_key [:entity_id], :entities, name: :fk_profile_entries_entity, on_delete: :cascade
      add_foreign_key [:robot_id], :robots, name: :fk_profile_entries_robot, on_delete: :set_null
    end

    add_index :profile_entries, %i[entity_id created_at id], name: :idx_profile_entries_entity
    run 'CREATE INDEX idx_profile_entries_sources ON profile_entries USING gin (source_node_ids)'
  end

  # A permanently deleted node leaves every entry that cited it; an entry
  # it was the only source of goes with it
  def create_purge_trigger
    run <<~SQL
      CREATE FUNCTION profile_entries_node_purged() RETURNS trigger
        LANGUAGE plpgsql AS $$
      BEGIN
        DELETE FROM profile_entries
        WHERE source_node_ids @> ARRAY[OLD.id]::bigint[]
          AND array_remove(source_node_ids, OLD.id) = '{}'::bigint[];
        UPDATE profile_entries
        SET source_node_ids = array_remove(source_node_ids, OLD.id)
        WHERE source_node_ids @> ARRAY[OLD.id]::bigint[];
        RETURN OLD;
      END;
      $$
    SQL
    run <<~SQL
      CREATE TRIGGER profile_entries_node_purged
        AFTER DELETE ON nodes
        FOR EACH ROW EXECUTE FUNCTION profile_entries_node_purged()
    SQL
  end

  def comment
    table = 'Profiles: short, durable statements about an entity that go ahead of recalled memories in a context'
    run "COMMENT ON TABLE profile_entries IS #{db.literal(table)}"
    {
      entity_id: 'Entity the entry was written for; never rewritten by a merge (a profile is read over the entity family)',
      kind: 'identity, attribute, relationship or instruction (checked in code)',
      content: 'The statement, at most profile.max_entry_length characters (checked in code)',
      source_node_ids: 'Ids of the nodes the entry came from; a permanently deleted node is taken out by trigger',
      robot_id: 'Robot that wrote the entry (NULL when that robot was deleted)',
      deleted_at: 'Soft delete timestamp (NULL when the entry is part of the profile)'
    }.each { |column, text| run "COMMENT ON COLUMN profile_entries.#{column} IS #{db.literal(text)}" }
  end
end
