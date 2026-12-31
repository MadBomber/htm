# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# Controlled tag vocabularies: the terms of published taxonomies (MeSH, SKOS
# thesauri), loaded by HTM::DomainImport and never shipped with the gem.
#
# - vocabulary_terms: one row per term of one vocabulary, with the one tag
#                     name it has (path), its other positions (extra_paths)
#                     and the names a text is searched for (names)
# - tags.vocabulary_term_id: the term a tag stands for; NULL for every tag
#                     that was not made from a vocabulary
#
# The table is empty until a vocabulary is imported.
class CreateVocabularyTerms < HTM::Migration
  def up
    create_terms
    create_indexes
    link_tags
    comment
  end

  def down
    drop_index :tags, :vocabulary_term_id, name: :idx_tags_vocabulary_term
    alter_table(:tags) { drop_column :vocabulary_term_id }
    drop_table(:vocabulary_terms)
  end

  private

  def create_terms
    create_table(:vocabulary_terms) do
      primary_key :id, type: :Bignum
      String :vocabulary, text: true, null: false
      String :external_id, text: true, null: false
      String :label, text: true, null: false
      String :path, text: true, null: false
      column :extra_paths, 'text[]', null: false, default: Sequel.lit("'{}'::text[]")
      column :synonyms, 'text[]', null: false, default: Sequel.lit("'{}'::text[]")
      column :names, 'text[]', null: false, default: Sequel.lit("'{}'::text[]")
      column :created_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
      column :updated_at, :timestamptz, null: false, default: Sequel::CURRENT_TIMESTAMP
    end
  end

  def create_indexes
    add_index :vocabulary_terms, %i[vocabulary external_id], unique: true, name: :idx_vocabulary_terms_external_id
    add_index :vocabulary_terms, %i[vocabulary path], name: :idx_vocabulary_terms_path
    # A bulk load would otherwise leave thousands of entries in the indexes'
    # pending lists, which every lookup reads through until the next vacuum
    run 'CREATE INDEX idx_vocabulary_terms_names ON vocabulary_terms USING gin (names) WITH (fastupdate = off)'
    run "CREATE INDEX idx_vocabulary_terms_label_text ON vocabulary_terms USING gin (to_tsvector('english', label)) WITH (fastupdate = off)"
  end

  def link_tags
    alter_table(:tags) do
      add_column :vocabulary_term_id, :Bignum
      add_foreign_key [:vocabulary_term_id], :vocabulary_terms, name: :fk_tags_vocabulary_term, on_delete: :set_null
    end
    add_index :tags, :vocabulary_term_id, name: :idx_tags_vocabulary_term
  end

  def comment
    run "COMMENT ON TABLE vocabulary_terms IS #{db.literal('Terms of published taxonomies that tags can be taken from')}"
    {
      vocabulary: 'Name the vocabulary was imported under, e.g. mesh',
      external_id: "The publisher's identifier of the term, e.g. D004314",
      label: 'The name as published, e.g. Heart Defects, Congenital',
      path: 'The one tag name of the term: a level per broader term, from the top',
      extra_paths: 'Tag names of its other positions in the taxonomy; the term is found under them too',
      synonyms: 'Other names as published',
      names: 'Label and synonyms in lowercase without punctuation, compared with the phrases of a text'
    }.each { |column, text| run "COMMENT ON COLUMN vocabulary_terms.#{column} IS #{db.literal(text)}" }
    run "COMMENT ON COLUMN tags.vocabulary_term_id IS #{db.literal('Vocabulary term the tag stands for (NULL for a free tag)')}"
  end
end
