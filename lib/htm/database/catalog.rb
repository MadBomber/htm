# frozen_string_literal: true

require_relative 'catalog_queries'

class HTM
  class Database
    # What a database holds, read from PostgreSQL's catalogs, and the
    # difference between two readings. The migrator compares the database before
    # and after an extension's migration; Drift compares it with db/schema.sql.
    #
    # Objects that belong to a PostgreSQL extension are left out. Rows, the
    # value a sequence has reached, comments, owners and privileges are not read.
    module Catalog
      SCHEMA = 'public'

      # The kinds of object an HTM extension can own; it cannot own functions
      # or types, which pg_dump cannot leave out of db/schema.sql
      RELATION_KINDS = ['table', 'view', 'materialized view', 'sequence', 'foreign table'].freeze

      # A table recording which migrations of an extension have run
      VERSION_TABLE_SUFFIX = '_schema_migrations'

      # One difference between two snapshots: an object (item nil), or a
      # column, index, constraint, trigger, ... of it. before is nil
      # for one that was added, after for one that is missing.
      Change = Data.define(:kind, :name, :item, :before, :after) do
        # @return [String] e.g. "table nodes: column mood added (text)"
        def to_s = "#{[kind, name].join(' ')}: #{[item, outcome].compact.join(' ')}"

        # @return [String] what happened, with the definitions of a column or index
        def outcome
          return "missing" unless after
          return after.empty? ? "added" : "added (#{after})" unless before

          "changed from (#{before}) to (#{after})"
        end
      end

      module_function

      # @param db [Sequel::Database]
      # @return [Hash{Array(String, String) => Hash{String => String}}]
      #   definitions by item, by [kind, name], of everything in every schema.
      #   Names outside SCHEMA begin with their schema's.
      def snapshot(db)
        schemas(db).reduce(outside_schemas(db)) { |objects, schema| objects.merge(read_schema(db, schema)) }
      end

      # @return [Array<String>] the schemas that are not PostgreSQL's own
      def schemas(db) = db.fetch(Queries::SCHEMAS).select_map(:name)

      # @return [Hash] the PostgreSQL extensions, and the schemas other than SCHEMA, as in snapshot
      def outside_schemas(db)
        others = (schemas(db) - [SCHEMA]).to_h { [['schema', it], { '' => '' }] }
        postgres_extensions(db).merge(others)
      end

      # @return [Hash] the installed PostgreSQL extensions, as in snapshot
      def postgres_extensions(db)
        db[:pg_extension].select_map(:extname).to_h { [['PostgreSQL extension', it], { '' => '' }] }
      end

      # @param schema [String] the schema to read
      # @param label [String] put before each name
      # @return [Hash] what the schema holds, as in snapshot. Its own name is
      #   taken out of the definitions, so two schemas can be compared.
      def read_schema(db, schema, label: schema == SCHEMA ? '' : "#{schema}.")
        own = /(?<![\w.])(?:#{Regexp.union(schema, SCHEMA)})\./
        db.fetch(format(Queries::OBJECTS, schema: db.literal(schema))).each_with_object({}) do |row, objects|
          item, name, definition = row.values_at(:item, :name, :definition).map { it.to_s.gsub(own, '') }
          (objects[[row[:kind], "#{label}#{name}"]] ||= {})[item] = definition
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
        sql = "SELECT kind, relname FROM (#{format(Queries::RELATIONS, schema: "'#{SCHEMA}'")}) rel " \
              "WHERE starts_with(relname, $1) ORDER BY kind <> 'table', relname"
        conn.exec_params(sql, [prefix]).values
      end

      # @param conn [PG::Connection]
      # @return [Array<String>] the prefixes, without the underscore, that have a versions table
      def extension_names(conn)
        relations(conn, '').filter_map do |kind, name|
          name.delete_suffix(VERSION_TABLE_SUFFIX) if kind == 'table' && name.end_with?(VERSION_TABLE_SUFFIX)
        end
      end
    end
  end
end
