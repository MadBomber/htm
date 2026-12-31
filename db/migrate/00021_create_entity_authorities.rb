# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# Entity authorities: published lists of real things (genes, diseases), each
# with an identifier, an approved name and synonyms, loaded by
# HTM::DomainImport and never shipped with the gem.
#
# - authority_records:  one row per record of one authority
# - entity_identifiers: the identifiers an entity is known to have
#
# Both are empty until an authority is imported.
class CreateEntityAuthorities < HTM::Migration
  def up
    create_records
    create_identifiers
    comment
  end

  def down
    drop_table(:entity_identifiers)
    drop_table(:authority_records)
  end

  private

  def create_records
    create_table(:authority_records) do
      primary_key :id, type: :Bignum
      String :authority, text: true, null: false
      String :external_id, text: true, null: false
      String :entity_type, text: true, null: false
      String :name, text: true, null: false
      column :names, 'text[]', null: false, default: Sequel.lit("'{}'::text[]")
      column :folded, 'text[]', null: false, default: Sequel.lit("'{}'::text[]")
      column :created_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
      column :updated_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
    end
    add_index :authority_records, %i[authority external_id], unique: true, name: :idx_authority_records_external_id
    # fastupdate off: see 00020
    run 'CREATE INDEX idx_authority_records_names ON authority_records USING gin (names) WITH (fastupdate = off)'
    run 'CREATE INDEX idx_authority_records_folded ON authority_records USING gin (folded) WITH (fastupdate = off)'
  end

  def create_identifiers
    create_table(:entity_identifiers) do
      primary_key :id, type: :Bignum
      foreign_key :entity_id, :entities, type: :Bignum, null: false, on_delete: :cascade
      String :authority, text: true, null: false
      String :external_id, text: true, null: false
      column :created_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
    end
    add_index :entity_identifiers, %i[entity_id authority external_id], unique: true, name: :idx_entity_identifiers_unique
    add_index :entity_identifiers, %i[external_id authority], name: :idx_entity_identifiers_external_id
  end

  def comment
    run "COMMENT ON TABLE authority_records IS #{db.literal('Records of published authority files: one real thing each, with its identifier and names')}"
    run "COMMENT ON TABLE entity_identifiers IS #{db.literal('Identifiers of entities in published authorities')}"
    {
      'authority_records.authority' => 'Name the authority was imported under, e.g. hgnc',
      'authority_records.external_id' => 'The identifier with its prefix, e.g. HGNC:4984',
      'authority_records.entity_type' => 'Entity type the record is of, e.g. gene',
      'authority_records.name' => 'Approved name, e.g. HMGN1',
      'authority_records.names' => 'Approved name and synonyms as published',
      'authority_records.folded' => 'The same in lowercase without punctuation, for authorities matched whatever the case',
      'entity_identifiers.entity_id' => 'The entity; a merged entity keeps its own identifiers',
      'entity_identifiers.authority' => 'Authority that gives the identifier, e.g. hgnc',
      'entity_identifiers.external_id' => 'The identifier with its prefix, e.g. HGNC:4984'
    }.each { |column, text| run "COMMENT ON COLUMN #{column} IS #{db.literal(text)}" }
  end
end
