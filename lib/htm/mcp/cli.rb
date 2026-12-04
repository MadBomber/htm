# frozen_string_literal: true

require_relative "error_suggestion"

class HTM
  module MCP
    # CLI commands for htm_mcp executable
    module CLI
      module_function

      def print_help
        puts <<~HELP
          HTM MCP Server v#{HTM::VERSION} - Memory management for AI assistants

          USAGE:
            htm_mcp [COMMAND]

          COMMANDS:
            server    Start the MCP server (default if no command given)
            stdio     Alias for server (for MCP client compatibility)
            setup     Initialize the database schema
            init      Alias for setup
            verify    Verify database connection and extensions
            stats     Show memory statistics
            config    Output default configuration to STDOUT
            tasks     Run HTM's asgard tasks: db, enrich, files, tags (needs the asgard gem)
            version   Show HTM version
            help      Show this help message

          ENVIRONMENT VARIABLES:

            Note: Nested config uses double underscores (e.g., HTM_EMBEDDING__PROVIDER)

            Environment:
              HTM_ENV                       Environment name: development, test, production
                                            (priority: HTM_ENV > RAILS_ENV > RACK_ENV > 'development')

            Database:
              HTM_DATABASE__URL             PostgreSQL connection URL (preferred)
                                            Example: postgresql://user:pass@localhost:5432/htm_development
              HTM_DATABASE__HOST            Database host (default: localhost)
              HTM_DATABASE__PORT            Database port (default: 5432)
              HTM_DATABASE__NAME            Database name
              HTM_DATABASE__USER            Database username
              HTM_DATABASE__PASSWORD        Database password
              HTM_DATABASE__SSLMODE         SSL mode (default: prefer)
              HTM_DATABASE__POOL_SIZE       Connection pool size (default: 10)

            Embedding:
              HTM_EMBEDDING__PROVIDER       Provider (default: lms)
              HTM_EMBEDDING__MODEL          Model (default: text-embedding-nomic-embed-text-v1.5)
              HTM_EMBEDDING__DIMENSIONS     Dimensions (default: 768)
              HTM_EMBEDDING__TIMEOUT        Timeout seconds (default: 120)
              HTM_EMBEDDING__MAX_DIMENSION  Max dimensions (default: 2000)

            Tag Extraction:
              HTM_TAG__PROVIDER             Provider (default: lms)
              HTM_TAG__MODEL                Model (default: google/gemma-3-4b)
              HTM_TAG__TIMEOUT              Timeout seconds (default: 180)
              HTM_TAG__MAX_DEPTH            Max hierarchy depth (default: 4)

            Proposition Extraction:
              HTM_PROPOSITION__PROVIDER     Provider (default: lms)
              HTM_PROPOSITION__MODEL        Model (default: google/gemma-3-4b)
              HTM_PROPOSITION__TIMEOUT      Timeout seconds (default: 180)
              HTM_PROPOSITION__ENABLED      Enable extraction (default: true)

            Chunking:
              HTM_CHUNKING__CHUNK_SIZE      Max chars per chunk (default: 1024)
              HTM_CHUNKING__CHUNK_OVERLAP   Chunk overlap chars (default: 64)

            Job Backend:
              HTM_JOB__BACKEND              Backend: fiber (default), thread, inline, active_job, sidekiq

            Provider API Keys:
              HTM_PROVIDERS__LMS__URL              LM Studio URL (default: http://localhost:1234/v1)
              HTM_PROVIDERS__LMS__API_KEY          LM Studio API key (only if the server requires auth)
              HTM_PROVIDERS__APFEL__URL            apfel URL (unset: the apfel gem's own base URL)
              HTM_PROVIDERS__OPENAI__API_KEY       OpenAI API key
              HTM_PROVIDERS__ANTHROPIC__API_KEY    Anthropic API key
              HTM_PROVIDERS__GEMINI__API_KEY       Google Gemini API key
              HTM_PROVIDERS__AZURE__API_KEY        Azure OpenAI API key
              HTM_PROVIDERS__AZURE__ENDPOINT       Azure OpenAI endpoint

            Other:
              HTM_LOG_LEVEL                 Log level (default: info)
              HTM_CONNECTION_TIMEOUT        Connection timeout seconds (default: 60)
              HTM_TELEMETRY_ENABLED         Enable OpenTelemetry (default: false)

          OPTIONS:
            -c, --config [PATH]   Without PATH: output default config to STDOUT
                                  With PATH: load config from YAML file

          EXAMPLES:
            # Generate a config file template
            htm_mcp --config > my_config.yml

            # Start server with custom config
            htm_mcp --config my_config.yml

            # First-time setup
            export HTM_DATABASE__URL="postgresql://postgres@localhost:5432/htm"
            htm_mcp setup

            # Verify connection
            htm_mcp verify

            # Use test database
            HTM_ENV=test htm_mcp setup
            HTM_ENV=test htm_mcp stats

            # Start MCP server (for Claude Desktop)
            htm_mcp

            # List HTM's tasks, or one group's
            htm_mcp tasks
            htm_mcp tasks db help

            # Run tasks
            htm_mcp tasks db stats
            htm_mcp tasks tags tree database
            htm_mcp tasks files load docs/guide.md --force

          CLAUDE DESKTOP CONFIGURATION:
            Add to ~/.config/claude/claude_desktop_config.json:

            {
              "mcpServers": {
                "htm-memory": {
                  "command": "/path/to/htm_mcp",
                  "env": {
                    "HTM_DATABASE__URL": "postgresql://postgres@localhost:5432/htm_development"
                  }
                }
              }
            }
        HELP
      end

      def check_database_config!
        return if HTM.config.database_configured?

        warn "Error: Database not configured."
        warn "Set HTM_DATABASE__URL or HTM_DATABASE__NAME, or database.url / database.name"
        warn "in a config file (--config FILE or ~/.config/htm/htm.yml)."
        warn "Run 'htm_mcp help' for details."
        exit 1
      end

      def print_error_suggestion(error_message)
        warn ""
        suggestion_lines_for(error_message.to_s.downcase).each { |line| warn line }
      end

      # Fix-it lines for a downcased database error message
      def suggestion_lines_for(msg)
        suggestion = ErrorSuggestion::ALL.find { it.applies_to?(msg) } || ErrorSuggestion::FALLBACK
        suggestion.lines_for(extract_dbname(ENV['HTM_DATABASE__URL'] || ENV.fetch('HTM_DATABASE__NAME', nil)))
      end

      def extract_dbname(url_or_name)
        return url_or_name unless url_or_name&.include?("://")

        # Extract database name from URL like postgresql://user@host:port/dbname
        if url_or_name =~ %r{/([^/?]+)(?:\?|$)}
          ::Regexp.last_match(1)
        else
          "htm_development"
        end
      end

      # Print a title underlined with "=" and followed by a blank line
      def print_heading(title)
        puts title, "=" * title.length, ""
      end

      # Warn each line, then exit with status 1
      def exit_with(*lines)
        warn(*lines)
        exit 1
      end

      # Warn the error's backtrace when DEBUG is set, then exit with status 1
      def exit_with_backtrace(error)
        warn error.backtrace.first(5).join("\n") if ENV['DEBUG']
        exit 1
      end

      # Report a failed command with a fix-it suggestion, then exit with status 1
      def fail_with_error(heading, error)
        message = error.message
        warn "#{heading}: #{message}"
        print_error_suggestion(message)
        exit_with_backtrace(error)
      end

      def run_setup
        print_heading("HTM Database Setup")
        check_database_config!

        HTM::Database.setup
        puts
        puts "Database initialized successfully!", "You can now start the MCP server with: htm_mcp"
      rescue => e
        fail_with_error("Setup failed", e)
      end

      def run_verify
        print_heading("HTM Database Verification")
        check_database_config!

        HTM::Database.info
        puts
        warn_pending_migrations(check_migration_status)
        puts "Database connection verified!"
      rescue => e
        fail_with_error("Verification failed", e)
      end

      # Print a blank line, plus a warning when migrations are pending
      def warn_pending_migrations(pending)
        puts
        return unless pending.positive?

        warn "Warning: #{pending} pending migration(s) detected.", "  Run 'htm_mcp setup' to apply pending migrations."
        puts
      end

      # Print each migration's status; returns the number pending
      def check_migration_status
        migrations = available_migrations

        # Ensure Sequel connection for migration check
        HTM::SequelConfig.establish_connection!

        print_migration_status(migrations, applied_migration_versions)
      end

      # Migration files under db/migrate as { version:, name: }, oldest first
      def available_migrations(migrations_path = File.expand_path('../../../db/migrate', __dir__))
        Dir.glob(File.join(migrations_path, '*.rb'))
           .map { migration_entry(it) }
           .sort_by { it[:version] }
      end

      def migration_entry(file)
        name = File.basename(file, '.rb')
        { version: name.split('_').first, name: }
      end

      # Versions recorded in schema_migrations; none when the table is missing
      def applied_migration_versions
        HTM.db[:schema_migrations].select_order_map(:version)
      rescue Sequel::DatabaseError
        []
      end

      # Print the migration list and counts; returns the number pending
      def print_migration_status(migrations, applied_versions)
        puts "Migration Status", MIGRATION_RULE
        return print_no_migrations if migrations.empty?

        puts(migrations.map { migration_line(it, applied_versions) })

        applied_count = applied_versions.length
        pending_count = migrations.length - applied_count

        puts MIGRATION_RULE, "  #{applied_count} applied, #{pending_count} pending"
        pending_count
      end

      MIGRATION_RULE = ("-" * 80).freeze

      # "+ name" for an applied migration, "- name" for a pending one
      def migration_line(migration, applied_versions)
        mark = applied_versions.include?(migration[:version]) ? "+" : "-"
        "  #{mark} #{migration[:name]}"
      end

      # Report that there are no migration files; returns 0 pending
      def print_no_migrations
        puts "  No migration files found"
        0
      end

      def output_default_config
        defaults_path = File.expand_path('../config/defaults.yml', __dir__)
        exit_with("Error: defaults.yml not found at #{defaults_path}") unless File.exist?(defaults_path)

        puts File.read(defaults_path)
      end

      def load_config_file(path)
        exit_with("Error: Config file not found: #{path}") unless File.exist?(path)

        env = HTM::Config.env.to_sym
        apply_config(config_for_env(read_config_yaml(path), env))

        warn "Loaded configuration from: #{path}"
        warn "Environment: #{env}"
      rescue => e
        warn "Error loading config file: #{e.message}"
        exit_with_backtrace(e)
      end

      # A YAML config file as a symbol-keyed hash (empty when the file is)
      def read_config_yaml(path)
        require 'yaml'
        YAML.safe_load_file(path, permitted_classes: [Symbol], symbolize_names: true, aliases: true) || {}
      end

      # The defaults section merged with the environment's overrides
      def config_for_env(config_data, env)
        deep_merge(config_data[:defaults] || {}, config_data[env] || {})
      end

      def deep_merge(base, override)
        base.merge(override) do |_key, old_val, new_val|
          if old_val.is_a?(Hash) && new_val.is_a?(Hash)
            deep_merge(old_val, new_val)
          else
            new_val.nil? ? old_val : new_val
          end
        end
      end

      # Nested config sections a config file may set
      CONFIG_SECTIONS = %i[
        database service embedding tag proposition chunking
        circuit_breaker relevance job providers
      ].freeze

      def apply_config(config)
        HTM.configure { apply_settings(it, config) }
      end

      # Copy a config hash's sections and top-level scalars onto HTM's config
      def apply_settings(htm_config, config)
        CONFIG_SECTIONS.each { apply_section(htm_config, it, config[it]) }
        apply_scalars(htm_config, config)
      end

      # Top-level settings: week_start, connection_timeout and log_level when
      # given, telemetry_enabled when not nil (false turns it off)
      def apply_scalars(htm_config, config)
        settings  = config.slice(:week_start, :connection_timeout, :log_level).select { |_, value| value }
        telemetry = config[:telemetry_enabled]
        settings[:telemetry_enabled] = telemetry unless telemetry.nil?
        assign_values(htm_config, settings)
      end

      def apply_section(config, section_name, values)
        return unless values.is_a?(Hash)

        section = config.send(section_name)
        values.each do |key, value|
          next if value.nil?

          if value.is_a?(Hash)
            # Handle nested sections (like providers.openai)
            assign_values(section.send(key), value)
          else
            section.send("#{key}=", value)
          end
        end
      end

      # Call target.key = value for each non-nil value
      def assign_values(target, values)
        values.each { |key, value| target.send("#{key}=", value) unless value.nil? }
      end

      def run_stats
        print_heading("HTM Memory Statistics")
        check_database_config!

        HTM::SequelConfig.establish_connection!
        puts stats_lines(memory_counts)
      rescue => e
        fail_with_error("Stats failed", e)
      end

      # Record counts across memory plus the database's size
      def memory_counts
        nodes = HTM::Models::Node
        {
          nodes:           nodes.count,
          deleted:         nodes.deleted.count,
          with_embeddings: nodes.with_embeddings.count,
          tags:            HTM::Models::Tag.count,
          robots:          HTM::Models::Robot.count,
          files:           HTM::Models::FileSource.count,
          db_size:         HTM.db.fetch("SELECT pg_size_pretty(pg_database_size(current_database())) AS size").first[:size]
        }
      end

      # The stats report's lines for memory_counts
      def stats_lines(counts)
        [
          "Nodes:   #{counts[:nodes]} active, #{counts[:deleted]} deleted, #{counts[:with_embeddings]} with embeddings",
          "Tags:    #{counts[:tags]}",
          "Robots:  #{counts[:robots]}",
          "Files:   #{counts[:files]}",
          "",
          "Database size: #{counts[:db_size]}"
        ]
      end

      def print_version
        puts "HTM #{HTM::VERSION}"
      end

      # Commands that take no arguments, by name, and the method each runs
      COMMANDS = {
        'help' => :print_help, '-h' => :print_help, '--help' => :print_help,
        'version' => :print_version, '-v' => :print_version, '--version' => :print_version,
        'setup' => :run_setup, 'init' => :run_setup,
        'verify' => :run_verify,
        'stats' => :run_stats,
        'config' => :output_default_config
      }.freeze

      # Commands that start the server; 'stdio' is accepted for compatibility
      # with MCP clients that pass it as an argument
      SERVER_COMMANDS = ['server', 'stdio', nil].freeze

      # Run the command line; returns false when the server should start
      def run(args)
        args = args.dup

        # Handle -c / --config option first (can be combined with other commands)
        handle_config_option(args)

        command, *rest = args
        return false if SERVER_COMMANDS.include?(command&.downcase)

        run_command(command, rest)
        true
      end

      # Run a non-server command, or exit when it is unknown
      def run_command(command, rest)
        name = command.downcase
        return run_tasks(rest) if name == 'tasks'

        public_send(COMMANDS.fetch(name) { unknown_command!(command) })
      end

      def unknown_command!(command)
        kind = command.start_with?('-') ? 'option' : 'command'
        exit_with("Unknown #{kind}: #{command}", "Run 'htm_mcp help' for usage.")
      end

      # Handle -c / --config option, modifying args in place
      # Returns true if config was loaded, nil otherwise
      def handle_config_option(args)
        config_idx = args.index('-c') || args.index('--config')
        return nil unless config_idx

        # Remove the -c/--config flag and the argument after it
        _flag, config_path = args.slice!(config_idx, 2)

        if config_path.nil? || config_path.start_with?('-') || command?(config_path)
          # No path provided - output default config and exit
          output_default_config
          exit 0
        end

        load_config_file(config_path)
        true
      end

      def command?(arg)
        %w[help version setup init verify stats config server stdio tasks].include?(arg.downcase)
      end

      # Run HTM's asgard tasks (lib/htm/loki/*.loki) without a .loki file:
      # `htm_mcp tasks db stats` runs what `asgard db stats` runs in a project
      # that imports them. No arguments lists the tasks.
      #
      # @param args [Array<String>] The asgard command line
      # @return [Object] the task's result
      #
      def run_tasks(args)
        tasks = load_htm_tasks
        # Each task runs at most once per asgard invocation; start a fresh one
        [tasks, *tasks.subcommand_classes.values].uniq.each(&:_reset_ran!)
        tasks.start(args.empty? ? ["help"] : args)
      end

      # Load asgard and HTM's task files into its Tasks class
      #
      # @return [Class] Tasks
      #
      def load_htm_tasks
        require_asgard
        import "#{Asgard.glob_escape(HTM.loki_dir)}/*.loki"
        [Tasks, *Tasks.subcommand_classes.values].uniq.each(&:validate_deps!)
        Tasks
      end

      # Require the asgard gem, or exit with how to install it
      def require_asgard
        require "asgard"
      rescue LoadError
        exit_with("htm_mcp tasks runs HTM's asgard tasks; install asgard first:", "  gem install asgard")
      end
    end
  end
end
