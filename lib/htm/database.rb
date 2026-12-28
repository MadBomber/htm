# frozen_string_literal: true

require 'pg'
require 'uri'
require_relative 'migration'
require_relative 'database/extension'
require_relative 'database/drift'

class HTM
  # Database setup and configuration for HTM
  # Handles schema creation and database initialization using Sequel
  #
  # The class methods are the entry points (the htm command line, the MCP server);
  # the work is done by the modules nested here: Connection (connection
  # configs), Migrations, SchemaFile (db/schema.sql), Report (db info) and
  # Teardown (dropping the schema), and in lib/htm/database/: Extension (tables
  # another gem keeps here), Catalog (what a schema holds) and Drift.
  class Database
    # Every table created by db/migrate; keep in sync with db/schema.sql
    TABLES = %w[
      nodes node_tags node_relationships node_links tags robots robot_nodes
      file_sources entities entity_aliases node_entities recall_logs profile_entries
      vocabulary_terms authority_records entity_identifiers step_failures namespace_domains
      schema_migrations
    ].freeze

    # Every trigger function created by db/migrate; dropping a table does not drop them
    FUNCTIONS = %w[nodes_event_time profile_entries_node_purged].freeze

    # What setup does once the schema is up, by its dump_schema: value
    AFTER_SETUP = {
      true => lambda { |db_url|
        puts ""
        Database.dump_schema(db_url)
      }
    }.freeze

    extend ExtensionMethods

    class << self
      # Compare the live schema with db/schema.sql. Tables of registered
      # extensions are left out; any other table HTM does not know is reported.
      # Nothing is changed, but the database user must be allowed to create a
      # schema (it is rolled back).
      #
      # @return [Array<Catalog::Change>] what differs, each with a readable to_s; empty without drift
      #
      def drift = Drift.changes(HTM.db, File.read(SchemaFile::PATH), extensions)

      # Set up the HTM database schema: run the migrations, then load the models
      #
      # @param db_url [String] Database connection URL (uses ENV['HTM_DATABASE__URL'] if not provided)
      # @param dump_schema [Boolean, nil] Whether to dump schema to db/schema.sql after setup
      # @return [void]
      #
      def setup(db_url = nil, dump_schema: nil)
        connect_for_migrations
        puts "Running Sequel migrations..."
        Migrations.run_all
        HTM::SequelConfig.ensure_models_loaded!
        puts "HTM database schema created successfully"
        AFTER_SETUP[dump_schema]&.call(db_url)
      end

      # Run pending database migrations
      #
      # @return [void]
      #
      def migrate
        connect_for_migrations
        Migrations.run_all
        HTM::SequelConfig.ensure_models_loaded!
        puts "Database migrations completed"
      end

      # Show migration status
      #
      # @return [void]
      #
      def migration_status
        connect_for_migrations
        Migrations.sets.each do |set|
          Migrations.print_status(Migrations.available(set), Migrations.applied_versions(set), set.name)
        end
      end

      # Drop all tables of the registered extensions and of HTM (respects RAILS_ENV)
      #
      # HTM's tables go with CASCADE, which takes the foreign keys of an
      # extension's tables but not the tables: their rows would then point at
      # whatever memory gets the id next. So it refuses when the database has
      # an extension this process has not registered.
      #
      # @param db_url [String] Database connection URL (uses default_config if not provided)
      # @param unregistered [Symbol] :drop to drop the tables of unregistered extensions too
      # @return [void]
      # @raise [HTM::DatabaseError] when there are any, unless told to drop them; nothing is dropped
      #
      def drop(db_url = nil, unregistered: :refuse)
        config = config_for!(db_url)
        puts "Environment: #{HTM.env}"
        puts "Database: #{config[:dbname]}"

        Connection.open(config) do |conn|
          others = extensions.unregistered!(conn, :drop, unregistered)
          puts "Dropping HTM tables..."
          Teardown.drop_all(conn, [*extensions, *others])
        end
        puts "All HTM tables dropped"
      end

      # Seed database with sample data
      #
      # Loads and executes db/seeds.rb file following Rails conventions.
      #
      # @return [void]
      #
      def seed
        seeds_file = File.expand_path('../../db/seeds.rb', __dir__)

        unless File.exist?(seeds_file)
          puts "Error: Seeds file not found at #{seeds_file}"
          puts "  Please create db/seeds.rb with your seeding logic"
          exit 1
        end

        load seeds_file
      end

      # Dump current database schema to db/schema.sql (respects RAILS_ENV)
      #
      # Uses pg_dump to create a clean SQL schema file without data and
      # without the tables of extensions
      #
      # @param db_url [String] Database connection URL (uses default_config if not provided)
      # @param unregistered [Symbol] :leave_out to leave out the tables of unregistered extensions too
      # @return [void]
      # @raise [HTM::DatabaseError] when there are any, unless told to leave them out; nothing is written
      #
      def dump_schema(db_url = nil, unregistered: :refuse)
        config = config_for!(db_url)
        others = Connection.open(config) { extensions.unregistered!(it, :leave_out, unregistered) }
        SchemaFile.dump(config, [*extensions, *others])
      end

      # Load schema from db/schema.sql (respects RAILS_ENV)
      #
      # Uses psql to load the schema file
      #
      # @param db_url [String] Database connection URL (uses default_config if not provided)
      # @return [void]
      #
      def load_schema(db_url = nil) = SchemaFile.apply(config_for!(db_url))

      # Show database info (respects RAILS_ENV)
      #
      # @param db_url [String] Database connection URL (uses default_config if not provided)
      # @return [void]
      #
      def info(db_url = nil)
        config = config_for!(db_url)
        rule = "=" * 80
        puts "\nHTM Database Information (#{HTM.env})", rule
        Connection.open(config) { Report.print_all(it, config) }
        puts rule
      end

      # Parse database connection URL
      #
      # @param url [String] Connection URL (e.g., postgresql://user:pass@host:port/dbname)
      # @return [Hash, nil] Connection configuration hash
      # @raise [ArgumentError] If URL format is invalid
      #
      def parse_connection_url(url) = Connection.from_url(url)

      # Build config from individual environment variables
      #
      # @return [Hash, nil] Connection configuration hash
      #
      def parse_connection_params = Connection.from_env

      # Get default database configuration
      #
      # Uses HTM::Config for database settings, then HTM_DATABASE__URL, then
      # the HTM_DATABASE__* variables.
      #
      # @return [Hash, nil] Connection configuration hash with PG-style keys
      #
      def default_config
        htm_config = HTM.config
        return Connection.from_htm_config(htm_config.database_config) if htm_config.database_configured?

        url = ENV.fetch('HTM_DATABASE__URL', nil)
        config = url ? parse_connection_url(url) : parse_connection_params
        htm_config.validate_database_name!(config[:dbname]) if config
        config
      end

      private

      # @return [Hash, nil] the PG-style config for +db_url+, or default_config when nil
      # @raise [HTM::ConfigurationError] when +db_url+ names another environment's database
      def config_for(db_url)
        return default_config unless db_url

        config = parse_connection_url(db_url)
        HTM.config.validate_database_name!(config[:dbname])
        config
      end

      # @return [Hash] config_for(+db_url+)
      # @raise [RuntimeError] when there is no database configuration
      def config_for!(db_url) = config_for(db_url) || raise("Database configuration not found")

      # Connect without loading the models: their tables may not exist yet
      def connect_for_migrations
        require 'sequel'
        require_relative 'sequel_config'
        HTM::SequelConfig.establish_connection!(load_models: false)
      end
    end

    # PG-style connection configs ({ host:, port:, dbname:, user:,
    # password:, sslmode: }) from a URL, the environment or HTM::Config
    module Connection
      module_function

      # Yields a connection to the database +config+ names, closed afterwards
      #
      # @param config [Hash] PG-style connection config
      # @yieldparam conn [PG::Connection]
      # @return [Object] the block's value
      def open(config)
        conn = PG.connect(config)
        yield conn
      ensure
        conn&.close
      end

      # Parse database connection URL
      #
      # @param url [String, nil] Connection URL (e.g., postgresql://user:pass@host:port/dbname)
      # @return [Hash, nil] Connection configuration hash, nil without a URL
      # @raise [ArgumentError] If URL format is invalid
      #
      def from_url(url)
        return nil unless url

        uri = URI.parse(url)
        validate_uri!(uri)

        params = URI.decode_www_form(uri.query || '').to_h
        {
          host: uri.host,
          port: uri.port || 5432,
          dbname: uri.path&.slice(1..-1),
          user: HTM::Config::Database.decode_credential(uri.user),
          password: HTM::Config::Database.decode_credential(uri.password),
          sslmode: params['sslmode'] || 'prefer'
        }
      rescue URI::InvalidURIError => e
        raise ArgumentError, "Invalid database URL format: #{e.message}"
      end

      # Build config from individual environment variables
      #
      # @return [Hash, nil] Connection configuration hash, nil without HTM_DATABASE__NAME
      #
      def from_env
        return nil unless ENV['HTM_DATABASE__NAME']

        {
          host: ENV['HTM_DATABASE__HOST'] || 'localhost',
          port: (ENV['HTM_DATABASE__PORT'] || 5432).to_i,
          dbname: ENV.fetch('HTM_DATABASE__NAME', nil),
          user: ENV.fetch('HTM_DATABASE__USER', nil),
          password: ENV.fetch('HTM_DATABASE__PASSWORD', nil),
          sslmode: ENV['HTM_DATABASE__SSLMODE'] || 'prefer'
        }
      end

      # @param db_config [Hash] HTM::Config#database_config
      # @return [Hash] the same settings with PG-style keys
      def from_htm_config(db_config)
        {
          host: db_config[:host],
          port: db_config[:port],
          dbname: db_config[:database],
          user: db_config[:username],
          password: db_config[:password],
          sslmode: db_config[:sslmode] || 'prefer'
        }
      end

      # @raise [ArgumentError] unless +uri+ is a postgres URL with a host and a database name
      def validate_uri!(uri)
        scheme = uri.scheme
        unless scheme&.match?(/\Apostgres(?:ql)?\z/i)
          raise ArgumentError, "Invalid database URL scheme: #{scheme}. Expected 'postgresql' or 'postgres'."
        end

        host = uri.host
        raise ArgumentError, "Database URL must include a host" if host.nil? || host.empty?

        dbname = uri.path&.slice(1..-1)
        raise ArgumentError, "Database URL must include a database name (path segment)" if dbname.nil? || dbname.empty?
      end
    end

    # Runs HTM's Sequel migrations (db/migrate/, recorded in
    # schema_migrations), then those of each registered extension. Each
    # migration and its record are one transaction.
    module Migrations
      DIR = File.expand_path('../../db/migrate', __dir__)

      # HTM's own migrations; has what the migrator asks of an Extension
      Core = Data.define(:name, :dir, :versions_table) do
        # HTM's migrations may change anything
        def guard(_db, _migration) = yield
      end

      CORE = Core.new('HTM', DIR, :schema_migrations)

      # Key of the advisory lock held while migrating ("HTM"); it is per database
      LOCK_KEY = 0x48544d

      # Seconds between two tries for the lock
      LOCK_WAIT = 0.2

      module_function

      # @return [Array<Core, Extension>] HTM's migrations, then each registered extension's
      def sets = [CORE, *Database.extensions]

      # Run every migration not yet recorded, HTM's first. One process at a
      # time: another waits, and then finds nothing pending.
      #
      # @return [void]
      #
      def run_all
        db = HTM.db
        locked(db) { sets.each { run_set(it, db) } }
        puts "All migrations completed"
      end

      # Run the block while no other process migrates the database. The lock
      # belongs to the connection, which the block's queries use too; it ends
      # with the connection if the process dies.
      #
      # @return [Object] the block's value
      def locked(db)
        db.synchronize do
          wait_for_lock(db)
          begin
            yield
          ensure
            db.get(Sequel.function(:pg_advisory_unlock, LOCK_KEY))
          end
        end
      end

      # Tries again and again, because a wait inside PostgreSQL would end at statement_timeout
      def wait_for_lock(db)
        0.step do |tries|
          break if db.get(Sequel.function(:pg_try_advisory_lock, LOCK_KEY))

          puts "Another process is migrating; waiting for it to finish..." if tries.zero?
          sleep LOCK_WAIT
        end
      end

      # Run every migration of +set+ not yet recorded in its versions table
      def run_set(set, db)
        ensure_table(set.versions_table, db)
        files = files(set)
        puts "#{set.name}: found #{files.length} migration files"
        files.each { run_file(it, set, db) }
      end

      # @return [Array<String>] the migration files of +set+, in the order they run
      # @raise [HTM::MigrationError] when two have the same number: the second would count as applied
      def files(set)
        files  = Dir.glob(File.join(set.dir, '*.rb'))
        shared = files.map { File.basename(it) }.group_by(&:to_i).values.find { it.size > 1 }
        raise MigrationError, "#{set.name} has several migrations with one number: #{shared.join(' and ')}" if shared

        files
      end

      # Create the versions table +table+ unless it exists
      def ensure_table(table, db)
        return if db.table_exists?(table)

        db.create_table(table) { String :version, primary_key: true, null: false }
      end

      # Run one migration file of +set+ unless its versions table records it
      def run_file(file, set, db)
        name = File.basename(file, '.rb')
        version = name.split('_').first
        versions = db[set.versions_table]
        return puts("  [x] #{name} (already migrated)") if versions.where(version:).any?

        puts "  --> Running #{name}..."
        db.transaction(rollback: :reraise) do
          set.guard(db, name) { apply(migration_class(file).new(db), name) }
          versions.insert(version:)
        end
        puts "      Completed"
      end

      # Run +migration+ if what it asserts is true
      #
      # @raise [HTM::MigrationError] with the messages of the assertions that failed
      def apply(migration, name)
        failed = migration.failed_assertions
        raise MigrationError, "#{name} was not run: #{failed.join('; ')}" if failed.any?

        migration.up
      end

      # The migration class +file+ defines. The file is loaded into a module of
      # its own, so migrations of the same name do not meet.
      #
      # @raise [HTM::MigrationError] unless the file defines exactly one
      def migration_class(file)
        space = Module.new
        load(file, space)
        classes = space.constants.map { space.const_get(it) }.grep(Class).select { it < HTM::Migration }
        return classes.first if classes.one?

        raise MigrationError, "#{file} must define one subclass of HTM::Migration, outside any module; it defines #{classes.size}"
      end

      # @return [Array<Hash>] { version:, name: } of every migration file of +set+, by version
      def available(set = CORE)
        migrations = files(set).map do |file|
          { version: File.basename(file).split('_').first.to_i, name: File.basename(file, '.rb') }
        end
        migrations.sort_by { |migration| migration[:version] }
      end

      # @return [Array<Integer>] versions recorded in the versions table of +set+ ([] before it exists)
      def applied_versions(set = CORE)
        HTM.db[set.versions_table].select_map(:version).map(&:to_i)
      rescue Sequel::DatabaseError
        []
      end

      # Print each available migration of +owner+, marked when applied, and a summary
      def print_status(available, applied, owner = CORE.name)
        rule = "=" * 100
        puts "\n#{owner} Migration Status", rule
        puts "No migration files found" if available.empty?
        available.each { |migration| puts "#{applied.include?(migration[:version]) ? '[x]' : '[ ]'} #{migration[:name]}" }
        applied_count = applied.length
        puts "\nSummary: #{applied_count} applied, #{available.length - applied_count} pending", rule
      end
    end

    # db/schema.sql: written with pg_dump, loaded with psql. It is HTM's
    # schema; tables of registered extensions are left out.
    module SchemaFile
      PATH = File.expand_path('../../db/schema.sql', __dir__)

      # Written above the dump
      HEADER = [
        "-- HTM Database Schema",
        "-- Auto-generated from database using pg_dump",
        "-- DO NOT EDIT THIS FILE MANUALLY",
        "-- Run 'htm db schema_dump' to regenerate",
        ""
      ].freeze

      # The first line of pg_dump output worth keeping
      CONTENT_START = /^(SET|CREATE|ALTER|--\s*Name:|COMMENT)/

      # pg_dump lines left out; \restrict and \unrestrict carry a random
      # token that changes on every dump
      NOISE = /^(?:SET |SELECT pg_catalog\.set_config|COMMENT ON EXTENSION|\\(?:un)?restrict )/

      module_function

      # Dump the schema of the database +config+ names to PATH
      #
      # @param config [Hash] PG-style connection config
      # @param left_out [Enumerable<Extension>] whose tables are not written
      # @return [void]
      #
      def dump(config, left_out = Database.extensions)
        puts "Dumping schema to #{PATH}..."
        File.write(PATH, read(config, left_out))
        puts "Schema dumped successfully to #{PATH}"
        puts "  Size: #{File.size(PATH)} bytes"
      end

      # @param config [Hash] PG-style connection config
      # @return [String] the schema of the database +config+ names, as dump writes it
      def read(config, left_out = Database.extensions)
        require 'open3'
        stdout, stderr, status = Open3.capture3(password_env(config), *dump_command(config), *exclusions(left_out))
        fail_with("Error dumping schema:", stderr) unless status.success?

        clean(stdout)
      end

      # Load PATH into the database +config+ names
      #
      # @param config [Hash] PG-style connection config
      # @return [void]
      #
      def apply(config)
        fail_with("Schema file not found: #{PATH}", "  Run 'htm db schema_dump' first to create it") unless File.exist?(PATH)

        puts "Loading schema from #{PATH}..."
        require 'open3'
        _, stderr, status = Open3.capture3(password_env(config), *load_command(config))
        fail_with("Error loading schema:", stderr) unless status.success?

        puts "Schema loaded successfully"
      end

      # @return [Array<String>] the pg_dump command line
      def dump_command(config)
        ['pg_dump', '--schema-only', '--no-owner', '--no-privileges', '--no-tablespaces',
         '--exclude-schema=_timescaledb_*', '--exclude-schema=information_schema', '--exclude-schema=pg_catalog',
         *connection_args(config)]
      end

      # @return [Array<String>] the pg_dump options that leave out the tables of +extensions+
      def exclusions(extensions) = extensions.map { "--exclude-table=#{Catalog::SCHEMA}.#{it.prefix}*" }

      # @return [Array<String>] the psql command line loading PATH; it stops
      #   at the first failing statement and exits non-zero
      def load_command(config) = ['psql', *connection_args(config), '-v', 'ON_ERROR_STOP=1', '-f', PATH, '--quiet']

      # @return [Array<String>] host, port, user and database options for pg_dump and psql
      def connection_args(config)
        ['-h', config[:host], '-p', config[:port].to_s, '-U', config[:user], '-d', config[:dbname]]
      end

      # @return [Hash] the environment passing the password to pg_dump and psql
      def password_env(config) = { 'PGPASSWORD' => config[:password] }

      # Clean up pg_dump output to make it more readable: a header, nothing
      # before the first statement, no SET lines or extension comments
      #
      # @param schema_dump [String] Raw pg_dump output
      # @return [String] Cleaned schema
      #
      def clean(schema_dump)
        lines = schema_dump.split("\n").drop_while { !it.match?(CONTENT_START) }
        (HEADER + lines.grep_v(NOISE)).join("\n").gsub(/\n{3,}/, "\n\n")
      end

      # Print +lines+ and exit with status 1
      def fail_with(*lines)
        puts(*lines)
        exit 1
      end
    end

    # The sections of Database.info
    module Report
      module_function

      # Print every section for the database behind +conn+
      def print_all(conn, config)
        print_connection_info(config)
        print_pg_version(conn)
        print_extensions_list(conn)
        print_table_counts(conn)
        Database.extensions.each { print_extension_tables(conn, it) }
        print_db_size(conn, config[:dbname])
      end

      def print_connection_info(config)
        puts "\nConnection:"
        puts "  Environment: #{HTM.env}"
        puts "  Host: #{config[:host]}"
        puts "  Port: #{config[:port]}"
        puts "  Database: #{config[:dbname]}"
        puts "  User: #{config[:user]}"
      end

      def print_pg_version(conn)
        version = conn.exec("SELECT version()").first['version']
        puts "\nPostgreSQL Version:"
        puts "  #{version.split(',').first}"
      end

      def print_extensions_list(conn)
        puts "\nExtensions:"
        conn.exec("SELECT extname, extversion FROM pg_extension ORDER BY extname").each do |ext|
          puts "  #{ext['extname']} (#{ext['extversion']})"
        end
      end

      def print_table_counts(conn)
        puts "\nHTM Tables:"
        print_counts(conn, TABLES)
      end

      # The tables of a registered extension, under its name
      def print_extension_tables(conn, extension)
        puts "\n#{extension.name} Tables:"
        tables = Catalog.relations(conn, extension.prefix).filter_map { |kind, name| name if kind == 'table' }
        puts "  not created" if tables.empty?
        print_counts(conn, tables)
      end

      def print_counts(conn, tables)
        tables.each do |table|
          count = conn.exec("SELECT COUNT(*) FROM #{PG::Connection.quote_ident(table)}").first['count']
          puts "  #{table}: #{count} rows"
        rescue PG::UndefinedTable
          puts "  #{table}: not created"
        end
      end

      def print_db_size(conn, dbname)
        size = conn.exec("SELECT pg_size_pretty(pg_database_size($1)) AS size", [dbname]).first['size']
        puts "\nDatabase Size: #{size}"
      end
    end

    # Dropping the tables of the registered extensions and of HTM
    module Teardown
      module_function

      # Drop every table of +extensions+, then every HTM table and function,
      # so the migrations can run again. Each step is reported; one that fails
      # is reported and skipped.
      def drop_all(conn, extensions = Database.extensions)
        extensions.each { drop_extension(conn, it) }
        TABLES.each { drop_step(conn, ["DROP TABLE IF EXISTS #{it} CASCADE"], "Dropped #{it}", "dropping #{it}") }
        FUNCTIONS.each { drop_step(conn, ["DROP FUNCTION IF EXISTS #{it}() CASCADE"], "Dropped #{it}()", "dropping #{it}()") }
      end

      # Drop every table, view and sequence of +extension+, its versions table included
      def drop_extension(conn, extension)
        Catalog.relations(conn, extension.prefix).each do |kind, name|
          statement = "DROP #{kind.upcase} IF EXISTS #{PG::Connection.quote_ident(name)} CASCADE"
          drop_step(conn, [statement], "Dropped #{name}", "dropping #{name}")
        end
      end

      # Run +statements+, then report +done+; on a PG error report "Error +what+"
      def drop_step(conn, statements, done, what)
        statements.each { conn.exec(it) }
        puts "  #{done}"
      rescue PG::Error => e
        puts "  Error #{what}: #{e.message}"
      end
    end
  end
end
