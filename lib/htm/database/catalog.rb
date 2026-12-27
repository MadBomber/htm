# frozen_string_literal: true

class HTM
  class Database
    # What a database schema holds, read from PostgreSQL's catalogs, and the
    # difference between two readings. The migrator compares the schema before
    # and after an extension's migration; Drift compares it with db/schema.sql.
    #
    # Objects that belong to a PostgreSQL extension, and sequences that belong
    # to a column, are left out. Rows, comments and privileges are not read.
    module Catalog
      SCHEMA = 'public'

      # The kinds of object an HTM extension can own; it cannot own functions
      # or types, which pg_dump cannot leave out of db/schema.sql
      RELATION_KINDS = ['table', 'view', 'materialized view', 'sequence', 'foreign table'].freeze

      # Tables, views and free-standing sequences of a schema
      RELATIONS_SQL = <<~SQL
        SELECT c.oid, c.relname, c.relkind, c.reloptions, c.relrowsecurity,
               CASE c.relkind WHEN 'v' THEN 'view' WHEN 'm' THEN 'materialized view'
                              WHEN 'S' THEN 'sequence' WHEN 'f' THEN 'foreign table' ELSE 'table' END AS kind
        FROM pg_class c
        WHERE c.relnamespace = '%<schema>s'::regnamespace AND c.relkind IN ('r', 'p', 'v', 'm', 'S', 'f')
          AND NOT EXISTS (
            SELECT 1 FROM pg_depend d
            WHERE d.classid = 'pg_class'::regclass AND d.objid = c.oid
              AND (d.deptype = 'e' OR (c.relkind = 'S' AND d.deptype IN ('a', 'i')))
          )
      SQL

      # One row per thing found: the object it belongs to (kind, name), what it
      # is (item, empty for the object itself) and its definition
      SNAPSHOT_SQL = <<~SQL.freeze
        WITH rel AS (#{RELATIONS_SQL})
        SELECT kind, relname::text AS name, '' AS item,
               concat_ws(' ', array_to_string(reloptions, ', '),
                         CASE WHEN relrowsecurity THEN 'row security' END,
                         CASE WHEN relkind IN ('v', 'm') THEN pg_get_viewdef(oid) END) AS definition
        FROM rel
        UNION ALL
        SELECT kind, relname, 'column ' || a.attname,
               concat_ws(' ', format_type(a.atttypid, a.atttypmod), CASE WHEN a.attnotnull THEN 'NOT NULL' END,
                         CASE WHEN a.attgenerated <> '' THEN 'GENERATED' END,
                         CASE WHEN a.attidentity <> '' THEN 'IDENTITY' END,
                         'DEFAULT ' || pg_get_expr(ad.adbin, ad.adrelid))
        FROM rel JOIN pg_attribute a ON a.attrelid = rel.oid
        LEFT JOIN pg_attrdef ad ON ad.adrelid = a.attrelid AND ad.adnum = a.attnum
        WHERE a.attnum > 0 AND NOT a.attisdropped AND relkind IN ('r', 'p', 'f')
        UNION ALL
        SELECT kind, rel.relname, 'index ' || ic.relname, pg_get_indexdef(i.indexrelid)
        FROM rel JOIN pg_index i ON i.indrelid = rel.oid JOIN pg_class ic ON ic.oid = i.indexrelid
        UNION ALL
        SELECT kind, relname, 'constraint ' || conname, pg_get_constraintdef(co.oid)
        FROM rel JOIN pg_constraint co ON co.conrelid = rel.oid AND co.contype <> 'n'
        UNION ALL
        SELECT kind, relname, 'trigger ' || tgname,
               pg_get_triggerdef(t.oid) || CASE t.tgenabled WHEN 'D' THEN ' (disabled)' ELSE '' END
        FROM rel JOIN pg_trigger t ON t.tgrelid = rel.oid AND NOT t.tgisinternal
        UNION ALL
        SELECT kind, relname, 'statistics ' || stxname, pg_get_statisticsobjdef(s.oid)
        FROM rel JOIN pg_statistic_ext s ON s.stxrelid = rel.oid
        UNION ALL
        SELECT 'function', p.proname || '(' || pg_get_function_identity_arguments(p.oid) || ')', '',
               concat_ws(' ', pg_get_function_result(p.oid), p.prosrc)
        FROM pg_proc p
        WHERE p.pronamespace = '%<schema>s'::regnamespace
          AND NOT EXISTS (SELECT 1 FROM pg_depend d
                          WHERE d.classid = 'pg_proc'::regclass AND d.objid = p.oid AND d.deptype = 'e')
        UNION ALL
        SELECT 'type', t.typname, '',
               (SELECT string_agg(e.enumlabel, ', ' ORDER BY e.enumsortorder) FROM pg_enum e WHERE e.enumtypid = t.oid)
        FROM pg_type t
        WHERE t.typnamespace = '%<schema>s'::regnamespace AND t.typtype IN ('e', 'd', 'r')
          AND NOT EXISTS (SELECT 1 FROM pg_depend d
                          WHERE d.classid = 'pg_type'::regclass AND d.objid = t.oid AND d.deptype = 'e')
        UNION ALL
        SELECT 'PostgreSQL extension', extname, '', '' FROM pg_extension
      SQL

      # One difference between two snapshots: an object (item nil), or a
      # column, index, constraint, trigger or statistics of it. before is nil
      # for one that was added, after for one that is missing.
      Change = Data.define(:kind, :name, :item, :before, :after) do
        # @return [String] e.g. "table nodes: column mood added (text)"
        def to_s = "#{[kind, name].join(' ')}: #{[item, outcome].compact.join(' ')}"

        # @return [String] what happened, with the definitions of a column or index
        def outcome
          return "missing" unless after
          return item ? "added (#{after})" : "added" unless before

          "changed from (#{before}) to (#{after})"
        end
      end

      module_function

      # @param db [Sequel::Database]
      # @param schema [String] the PostgreSQL schema to read
      # @return [Hash{Array(String, String) => Hash{String => String}}]
      #   definitions by item, by [kind, name] of the object. The names of the
      #   schema itself are taken out, so two schemas can be compared.
      def snapshot(db, schema = SCHEMA)
        qualifier = /\b(?:#{schema}|#{SCHEMA})\./
        db.fetch(format(SNAPSHOT_SQL, schema:)).each_with_object({}) do |row, objects|
          definitions = objects[row.values_at(:kind, :name)] ||= {}
          definitions[row[:item]] = row[:definition].to_s.gsub(qualifier, '')
        end
      end

      # @param before [Hash] a snapshot
      # @param after [Hash] a later snapshot
      # @return [Array<Change>] sorted by object; one change for an object only one of them has
      def diff(before, after)
        (before.keys | after.keys).sort.flat_map { |key| object_changes(key, before[key], after[key]) }
      end

      # @param before [Hash] a snapshot
      # @return [Array<Change>] from +before+ to what +db+ has now
      def changes_since(before, db) = diff(before, snapshot(db))

      # @param key [Array(String, String)] kind and name of the object
      # @param before [Hash, nil] its definitions by item, nil when it did not exist
      # @param after [Hash, nil] the same, nil when it no longer exists
      # @return [Array<Change>]
      def object_changes(key, before, after)
        return [Change.new(*key, nil, before && '', after && '')] unless before && after

        (before.keys | after.keys).filter_map do |item|
          old, new = [before, after].map { it[item] }
          Change.new(*key, item.empty? ? nil : item, old, new) unless old == new
        end
      end

      # The tables, views and sequences whose names begin with +prefix+
      #
      # @param conn [PG::Connection]
      # @param prefix [String]
      # @return [Array<Array(String, String)>] [kind, name], tables first
      def relations(conn, prefix)
        sql = "SELECT kind, relname FROM (#{format(RELATIONS_SQL, schema: SCHEMA)}) rel " \
              "WHERE starts_with(relname, $1) ORDER BY kind <> 'table', relname"
        conn.exec_params(sql, [prefix]).values
      end
    end
  end
end
