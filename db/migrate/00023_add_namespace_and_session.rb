# frozen_string_literal: true

require_relative '../../lib/htm/migration'

# Gives every row of memory a namespace, and nodes a session.
#
# PostgreSQL adds a column with a constant default without rewriting the
# table, so existing rows are in 'default' at once. The time goes into the
# unique indexes, which are built again with the namespace first. They also
# serve as the index on namespace.
class AddNamespaceAndSession < HTM::Migration
  TABLES = %i[nodes tags entities file_sources robots recall_logs].freeze

  # Unique before within the whole database, now within a namespace
  UNIQUE = {
    idx_nodes_content_hash_unique: ['nodes', 'content_hash', 'WHERE deleted_at IS NULL'],
    idx_tags_name_unique:          ['tags', 'name', ''],
    idx_entities_type_name_unique: ['entities', 'entity_type, lower(name)', 'WHERE deleted_at IS NULL AND merged_into_id IS NULL'],
    idx_file_sources_path_unique:  ['file_sources', 'file_path', '']
  }.freeze

  def up
    TABLES.each do |table|
      run "ALTER TABLE #{table} ADD COLUMN namespace text NOT NULL DEFAULT 'default'"
      run "COMMENT ON COLUMN #{table}.namespace IS 'The namespace the row belongs to; never read from another one'"
    end
    run 'ALTER TABLE nodes ADD COLUMN session_id text'
    run "COMMENT ON COLUMN nodes.session_id IS 'The conversation or run the node was remembered in'"

    replace_unique('namespace, ')
    run 'DROP INDEX idx_entities_type_lower_name'
    run 'CREATE INDEX idx_entities_type_lower_name ON entities (namespace, entity_type, lower(name))'
    run 'CREATE INDEX idx_robots_namespace_name ON robots (namespace, name)'
    run 'CREATE INDEX idx_recall_logs_namespace ON recall_logs (namespace, id)'
    run 'CREATE INDEX idx_nodes_session ON nodes (namespace, session_id, created_at, id) WHERE session_id IS NOT NULL'
  end

  def down
    refuse_other_namespaces!
    run 'DROP INDEX idx_nodes_session'
    run 'DROP INDEX idx_recall_logs_namespace'
    run 'DROP INDEX idx_robots_namespace_name'
    run 'DROP INDEX idx_entities_type_lower_name'
    run 'CREATE INDEX idx_entities_type_lower_name ON entities (entity_type, lower(name))'
    replace_unique('')
    run 'ALTER TABLE nodes DROP COLUMN session_id'
    TABLES.each { run "ALTER TABLE #{it} DROP COLUMN namespace" }
  end

  private

  def replace_unique(prefix)
    UNIQUE.each do |name, (table, columns, condition)|
      run "DROP INDEX #{name}"
      run "CREATE UNIQUE INDEX #{name} ON #{table} (#{prefix}#{columns}) #{condition}"
    end
  end

  # Without the column, the memory of every namespace would be one memory
  def refuse_other_namespaces!
    held = TABLES.select { @db[it].exclude(namespace: 'default').any? }
    return if held.empty?

    raise "#{held.join(', ')} hold rows outside the namespace 'default'; move or delete them before going back"
  end
end
