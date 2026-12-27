# frozen_string_literal: true

require 'sequel'
require_relative 'vector_session'

# Key connection checkout by fiber, not thread: jobs on the default :fiber
# backend run concurrently in one thread, and fibers sharing a connection
# read each other's query results (or deadlock)
Sequel.extension :fiber_concurrency
# HTM (Hierarchical Temporal Memory): memory management for LLM robots (see
# lib/htm.rb). This file adds its Sequel connection.
class HTM
  # Sequel database configuration and model loading
  #
  # Uses HTM::Config for database settings. Configuration can come from:
  # - Environment variables (HTM_DATABASE__URL, HTM_DATABASE__HOST, etc.)
  # - Programmatic configuration via HTM.configure
  #
  # Each fiber checks out its own pooled connection (the fiber_concurrency
  # extension), so the fiber job backend can run jobs concurrently.
  #
  module SequelConfig
    # What establish_connection! does with the models once connected, by its
    # load_models: value. false leaves them unloaded (migrations on a fresh
    # database); any other value loads them once their tables exist.
    MODEL_LOADING = { false => :leave_models_unloaded }.freeze

    # The model files in lib/htm/models, in the order they are required
    MODEL_FILES = %w[
      robot node robot_node tag node_tag node_relationship node_link file_source
      entity entity_alias node_entity recall_log profile_entry vocabulary_term authority_record entity_identifier
    ].freeze

    # Statement timeout (ms) when database.statement_timeout is not set
    DEFAULT_STATEMENT_TIMEOUT = 30_000

    # Wait (ms) for a free pooled connection when database.timeout is not set
    DEFAULT_POOL_TIMEOUT = 5_000

    # Held while connecting. Two threads or fibers that found no connection at
    # the same moment would each open one, and the models could then use another
    # one than HTM.db: what they write would be outside of its transactions.
    CONNECTING = Mutex.new

    class << self
      # Database connection instance
      # @return [Sequel::Database, nil]
      attr_reader :db

      # Establish database connection from HTM::Config. Safe to call from
      # several threads or fibers at once: one connects, the others wait.
      #
      # @param load_models [Boolean, nil] false to skip loading the models
      #   after connecting (when running migrations on a fresh database);
      #   loaded otherwise
      # @return [Sequel::Database] The database connection
      #
      def establish_connection!(load_models: nil)
        @db || CONNECTING.synchronize { @db || open_connection(load_models) }
      end

      # Check if models can be loaded (tables exist)
      #
      # @return [Boolean]
      #
      def models_loadable?
        @db&.table_exists?(:robots) || false
      rescue Sequel::DatabaseError
        false
      end

      # Ensure models are loaded
      #
      # Call this after migrations to ensure models are available
      # @return [void]
      #
      def ensure_models_loaded! = require_models

      # Load database configuration from HTM::Config
      #
      # @return [Hash] Database configuration hash
      #
      def load_database_config
        HTM.config.database_config
      end

      # Build connection string from config hash
      #
      # @param config [Hash] Database configuration
      # @return [String] PostgreSQL connection string
      #
      def build_connection_string(config)
        url = config[:url]
        return url if url

        user = config[:username] || config[:user]
        host = config[:host] || 'localhost'
        port = config[:port] || 5432
        "postgres://#{userinfo(user, config[:password])}#{host}:#{port}/#{config[:database]}"
      end

      # Check if connection is established and active
      #
      # @return [Boolean]
      #
      def connected?
        @db&.test_connection || false
      rescue Sequel::DatabaseError
        false
      end

      # Close all database connections
      #
      # @return [void]
      #
      def disconnect!
        @db&.disconnect
        @db = nil
      end

      # Verify required extensions are available
      #
      # @raise [RuntimeError] if required extensions are missing
      # @return [true]
      #
      def verify_extensions!
        required_extensions = {
          'vector' => 'pgvector extension',
          'pg_trgm' => 'PostgreSQL trigram extension'
        }

        missing = []
        required_extensions.each do |ext, name|
          result = @db["SELECT COUNT(*) AS cnt FROM pg_extension WHERE extname = ?", ext].first
          missing << name if result[:cnt].to_i.zero?
        end

        if missing.any?
          raise "Missing required PostgreSQL extensions: #{missing.join(', ')}"
        end

        true
      end

      # Session settings every pooled connection runs as it opens. Sequel
      # runs connect_sqls on each new connection, so the whole pool shares
      # them; a SET through Database#run reaches only one connection.
      #
      # @param config [Hash] Database configuration (statement_timeout: in ms)
      # @return [Array<String>] SQL statements
      #
      def session_sqls(config)
        timeout = Integer(config[:statement_timeout] || DEFAULT_STATEMENT_TIMEOUT)
        ["SET search_path TO public", "SET statement_timeout = #{timeout}"]
      end

      # Seconds to wait for a free pooled connection
      #
      # @param config [Hash] Database configuration (timeout: in ms)
      # @return [Float]
      #
      def pool_timeout(config) = (config[:timeout] || DEFAULT_POOL_TIMEOUT) / 1000.0

      # Get connection pool statistics
      #
      # @return [Hash] Pool statistics
      #
      def connection_stats
        pool = @db.pool
        size = { size: pool.max_size }
        size.merge(available: pool.available_connections.size, allocated: pool.allocated.size)
      rescue NoMethodError
        # Fallback for connection pools that don't support these methods
        size or raise
      end

      # Run raw SQL
      #
      # @param sql [String] SQL to execute
      # @return [void]
      #
      def execute(sql)
        @db.run(sql)
      end

      # Select a single value
      #
      # @param sql [String] SQL query
      # @return [Object] The value
      #
      def select_value(sql)
        @db[sql].first&.values&.first
      end

      private

      # @param load_models [Boolean, nil] as for .establish_connection!
      # @return [Sequel::Database]
      def open_connection(load_models)
        @db = connect(load_database_config)
        send(MODEL_LOADING.fetch(load_models, :load_models_if_ready))
        @db
      end

      # Open a connection pool with HTM's extensions and session settings
      #
      # @param config [Hash] Database configuration
      # @return [Sequel::Database]
      #
      def connect(config)
        ef_search = config.fetch(:hnsw_ef_search, HTM::VectorSession::DEFAULT_EF_SEARCH)
        db = Sequel.connect(build_connection_string(config), {
          max_connections: config[:pool] || 5,
          pool_timeout: pool_timeout(config),
          connect_sqls: session_sqls(config),
          after_connect: ->(conn) { HTM::VectorSession.prepare(conn, ef_search:) },
          preconnect: :concurrently,
          single_threaded: false
        })

        # PostgreSQL-specific extensions for JSONB and array handling
        db.extension :pg_json
        db.extension :pg_array
        db
      end

      # The userinfo part of a connection string, both parts percent-encoded
      #
      # @param user [String, nil]
      # @param password [String, nil]
      # @return [String] "user:password@", "user@" or ""
      #
      def userinfo(user, password)
        user &&= URI.encode_uri_component(user)
        return "#{user}:#{URI.encode_uri_component(password)}@" if password && !password.empty?

        user ? "#{user}@" : ''
      end

      def load_models_if_ready
        return unless models_loadable?

        require_models
        HTM::Domain.report_problems
      end

      def leave_models_unloaded = nil

      # Require all model files (once)
      def require_models
        return if @models_loaded

        MODEL_FILES.each { require_relative "models/#{it}" }

        @models_loaded = true
      end
    end
  end

  # Convenience method to access the database connection
  #
  # @return [Sequel::Database]
  #
  def self.db
    SequelConfig.db || SequelConfig.establish_connection!
  end
end
