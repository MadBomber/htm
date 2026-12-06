# frozen_string_literal: true

# HTM database tasks: htm db SUBCOMMAND
#
# The database is chosen by environment, HTM_ENV > RAILS_ENV > RACK_ENV >
# development, and named <service>_<environment> (htm_development,
# htm_test, ...). HTM_DATABASE__URL overrides the connection.
#
#   htm db create                 # create the database with pgvector and pg_trgm
#   htm db setup [--dump-schema]  # schema and migrations
#   HTM_ENV=test htm db reset --yes

require_relative "group"

class HTM
  class CLI < Thor
    # The database commands (htm db SUBCOMMAND): create, set up, migrate, inspect and reset it
    class Db < Thor
      include Group

      desc "create", "Create the database if it doesn't exist, with pgvector and pg_trgm"
      def create = htm_task { it::DatabaseCommands.create }

      desc "setup", "Set up the HTM database schema and run migrations"
      option :dump_schema, type: :boolean, default: false, desc: "Dump db/schema.sql afterwards"
      def setup = htm_task { HTM::Database.setup(dump_schema: options[:dump_schema]) }

      desc "migrate", "Run pending database migrations"
      def migrate = htm_task { HTM::Database.migrate }

      desc "status", "Show migration status"
      def status = htm_task { HTM::Database.migration_status }

      desc "drop", "Drop all HTM tables (destructive; asks unless --yes)"
      option :yes, aliases: "-y", type: :boolean, default: false, desc: "Skip the confirmation prompt"
      def drop = htm_task { it::DatabaseCommands.drop(confirm: options[:yes]) }

      desc "reset", "Drop all HTM tables and set the schema up again (destructive; asks unless --yes)"
      option :yes, aliases: "-y", type: :boolean, default: false, desc: "Skip the confirmation prompt"
      def reset = htm_task { it::DatabaseCommands.reset(confirm: options[:yes]) }

      desc "verify", "Verify the database connection and pgvector"
      def verify = htm_task { it::DatabaseCommands.verify }

      desc "console", "Open a psql console on the database"
      def console
        command = htm_task { it::DatabaseCommands.console_command }
        puts "Connecting to #{command.last} (#{HTM.env})..."
        exec(*command)
      end

      desc "seed", "Seed the database with sample data"
      def seed = htm_task { HTM::Database.seed }

      desc "info", "Show database info (size, tables, extensions)"
      def info = htm_task { HTM::Database.info }

      desc "stats", "Show record counts for all HTM tables"
      def stats = htm_task { it::DatabaseCommands.stats }

      desc "schema_dump", "Dump the current schema to db/schema.sql"
      def schema_dump = htm_task { HTM::Database.dump_schema }

      desc "schema_load", "Load the schema from db/schema.sql"
      def schema_load = htm_task { HTM::Database.load_schema }

      desc "rebuild_embeddings", "Clear every embedding and regenerate them all via the LLM (asks first)"
      def rebuild_embeddings = htm_task { it::DatabaseCommands.rebuild_embeddings }

      desc "rebuild_propositions", "Delete every proposition node and extract them again via the LLM (asks first)"
      def rebuild_propositions = htm_task { it::DatabaseCommands.rebuild_propositions }

      desc "rebuild_relationships", "Delete the related-memory edges and compute them again (no LLM calls)"
      def rebuild_relationships = htm_task { it::DatabaseCommands.rebuild_relationships }

      desc "purge_all", "Permanently delete soft-deleted and orphaned records (irreversible; asks first)"
      def purge_all = htm_task { it::DatabaseCommands.purge_all }
    end
  end
end
