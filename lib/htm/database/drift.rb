# frozen_string_literal: true

require_relative 'catalog'

class HTM
  class Database
    # How the live schema differs from db/schema.sql.
    #
    # The file is loaded into a schema of its own, in a transaction that is
    # always rolled back, so PostgreSQL describes both sides in the same words
    # and nothing is left behind.
    module Drift
      SCRATCH = 'htm_drift'

      # The names schema.sql gives to what it creates. Only these move to the
      # scratch schema: pgvector's and pg_trgm's types and operators stay.
      CREATED = /(?:^CREATE (?:UNIQUE )?\w+|SEQUENCE NAME) public\.(\w+)/

      module_function

      # @param db [Sequel::Database]
      # @param sql [String] the content of db/schema.sql
      # @param extensions [ExtensionRegistry] whose tables are left out
      # @return [Array<Catalog::Change>] from what +sql+ creates to what +db+ has; empty without drift
      def changes(db, sql, extensions)
        # Of another schema only its presence is reported, not each thing in it
        live = Catalog.read_schema(db, Catalog::SCHEMA).merge(Catalog.outside_schemas(db))
        Catalog.diff(expected(db, sql), live).reject { extensions.owns?(it.kind, it.name) }
      end

      # @return [Hash] what +sql+ creates, as in Catalog.snapshot
      def expected(db, sql)
        snapshot = nil
        db.transaction(savepoint: true, rollback: :always) do
          db.run("SET LOCAL client_min_messages = warning; CREATE SCHEMA #{SCRATCH}")
          db.run(rehome(sql))
          snapshot = Catalog.read_schema(db, SCRATCH, label: '').merge(Catalog.postgres_extensions(db))
        end
        snapshot
      end

      # @return [String] +sql+, creating everything in SCRATCH instead of public
      def rehome(sql)
        names = Regexp.union(sql.scan(CREATED).flatten.uniq)
        sql.gsub(/\bpublic\.(?=(?:#{names})\b)/, "#{SCRATCH}.")
      end
    end
  end
end
