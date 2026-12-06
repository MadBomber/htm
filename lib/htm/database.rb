# frozen_string_literal: true

require 'pg'
require 'uri'
require_relative 'database_docs'

class HTM
  # Database setup and configuration for HTM
  # Handles schema creation and database initialization using Sequel
  #
  # The class methods are the entry points (the htm command line, the MCP server);
  # the work is done by the modules nested here: Connection (connection
  # configs), Migrations, SchemaFile (db/schema.sql), Report (db info) and
  # Teardown (dropping the schema).
  class Database
    # Every table created by db/migrate; keep in sync with db/schema.sql
    TABLES = %w[
      nodes node_tags node_relationships node_links tags robots robot_nodes
      file_sources entities entity_aliases node_entities schema_migrations
    ].freeze

    # What setup does once the schema is up, by its dump_schema: value
    AFTER_SETUP = {
      true => lambda { |db_url|
        puts ""
        Database.dump_schema(db_url)
      }
    }.freeze

    class << self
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
        Migrations.print_status(Migrations.available, Migrations.applied_versions)
      end

      # Drop all HTM tables (respects RAILS_ENV)
      #
      # @param db_url [String] Database connection URL (uses default_config if not provided)
      # @return [void]
      #
      def drop(db_url = nil)
        config = config_for!(db_url)
        puts "Environment: #{HTM.env}"
        puts "Database: #{config[:dbname]}"

        conn = PG.connect(config)
        puts "Dropping HTM tables..."
        Teardown.drop_all(conn)
        conn.close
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
      # Uses pg_dump to create a clean SQL schema file without data
      #
      # @param db_url [String] Database connection URL (uses default_config if not provided)
      # @return [void]
      #
      def dump_schema(db_url = nil) = SchemaFile.dump(config_for!(db_url))

      # Load schema from db/schema.sql (respects RAILS_ENV)
      #
      # Uses psql to load the schema file
      #
      # @param db_url [String] Database connection URL (uses default_config if not provided)
      # @return [void]
      #
      def load_schema(db_url = nil) = SchemaFile.apply(config_for!(db_url))

      # Generate as-built database documentation (Markdown + ERDs) using pgdd
      #
      # @param db_url [String] Database connection URL (uses default_config if not provided)
      # @param output_dir [String] Where the pages and diagrams are written
      # @return [Array<String>] Paths of the files written
      #
      def generate_docs(db_url = nil, output_dir: HTM::DatabaseDocs::DEFAULT_OUTPUT)
        HTM::DatabaseDocs.new(config_for(db_url), output_dir: output_dir).call
      end

      # Show database info (respects RAILS_ENV)
      #
      # @param db_url [String] Database connection URL (uses default_config if not provided)
      # @return [void]
      #
      def info(db_url = nil)
        config = config_for!(db_url)
        conn = PG.connect(config)
        rule = "=" * 80
        puts "\nHTM Database Information (#{HTM.env})", rule
        Report.print_all(conn, config)
        conn.close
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

    # The Sequel migrations in db/migrate/ and the schema_migrations table
    # that records which have run
    module Migrations
      DIR = File.expand_path('../../db/migrate', __dir__)

      module_function

      # Run every migration in DIR not yet recorded in schema_migrations
      #
      # @return [void]
      #
      def run_all
        unless Dir.exist?(DIR)
          puts "No migrations directory found at #{DIR}"
          return
        end

        db = HTM.db
        ensure_table(db)
        files = Dir.glob("#{DIR}/*.rb")
        puts "Found #{files.length} migration files"
        files.each { run_file(it, db) }
        puts "All migrations completed"
      end

      # Create schema_migrations unless it exists
      def ensure_table(db)
        return if db.table_exists?(:schema_migrations)

        db.create_table(:schema_migrations) { String :version, primary_key: true, null: false }
      end

      # Run one migration file unless schema_migrations records it
      def run_file(file, db)
        version = File.basename(file).split('_').first
        name = File.basename(file, '.rb')
        migrations = db[:schema_migrations]

        if migrations.where(version: version).any?
          puts "  [x] #{name} (already migrated)"
        else
          puts "  --> Running #{name}..."
          require file
          Object.const_get(name.split('_')[1..].map(&:capitalize).join).new(db).up
          migrations.insert(version: version)
          puts "      Completed"
        end
      end

      # @return [Array<Hash>] { version:, name: } of every migration file, by version
      def available
        migrations = Dir.glob(File.join(DIR, '*.rb')).map do |file|
          { version: File.basename(file).split('_').first.to_i, name: File.basename(file, '.rb') }
        end
        migrations.sort_by { |migration| migration[:version] }
      end

      # @return [Array<Integer>] versions recorded in schema_migrations ([] before it exists)
      def applied_versions
        HTM.db[:schema_migrations].select_map(:version).map(&:to_i)
      rescue Sequel::DatabaseError
        []
      end

      # Print each available migration, marked when applied, and a summary
      def print_status(available, applied)
        rule = "=" * 100
        puts "\nMigration Status", rule
        puts "No migration files found in db/migrate/" if available.empty?
        available.each { |migration| puts "#{applied.include?(migration[:version]) ? '[x]' : '[ ]'} #{migration[:name]}" }
        applied_count = applied.length
        puts "\nSummary: #{applied_count} applied, #{available.length - applied_count} pending", rule
      end
    end

    # db/schema.sql: written with pg_dump, loaded with psql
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
      # @return [void]
      #
      def dump(config)
        puts "Dumping schema to #{PATH}..."
        require 'open3'
        stdout, stderr, status = Open3.capture3(password_env(config), *dump_command(config))
        fail_with("Error dumping schema:", stderr) unless status.success?

        File.write(PATH, clean(stdout))
        puts "Schema dumped successfully to #{PATH}"
        puts "  Size: #{File.size(PATH)} bytes"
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
        TABLES.each do |table|
          count = conn.exec("SELECT COUNT(*) FROM #{table}").first['count']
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

    # Dropping HTM's tables, functions and views
    module Teardown
      module_function

      # Drop every HTM table, reporting each step; a step that fails is
      # reported and skipped
      def drop_all(conn)
        TABLES.each { drop_step(conn, ["DROP TABLE IF EXISTS #{it} CASCADE"], "Dropped #{it}", "dropping #{it}") }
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
