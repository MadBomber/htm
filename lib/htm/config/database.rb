# frozen_string_literal: true

require 'uri'

class HTM
  class Config
    # HTM::Config's database settings: the database.url / database.*
    # components (kept in step with each other at load time), the
    # {service_name}_{environment} naming rule, and the connection hash
    # HTM::SequelConfig connects with. Mixed into HTM::Config.
    module Database
      # Component values that are defaults rather than configuration
      COMPONENT_DEFAULTS = { host: 'localhost', port: 5432 }.freeze

      # The parts of a database URL
      #
      # @param uri [URI::Generic] a postgresql:// URL
      # @return [Hash] host, port, name, user, password, sslmode (nil parts left out)
      #
      def self.url_components(uri)
        {
          host: uri.host,
          port: uri.port,
          name: uri.path&.sub(%r{^/}, ''),
          user: decode_credential(uri.user),
          password: decode_credential(uri.password),
          sslmode: URI.decode_www_form(uri.query || '').to_h['sslmode']
        }.compact
      end

      # Percent-decode a user or password read from a URL's userinfo
      def self.decode_credential(value) = value && URI.decode_uri_component(value)

      # The connection hash (see #database_config) for a database URL
      #
      # @param uri [URI::Generic] a postgresql:// URL
      # @param settings [Hash] pool:, timeout:, statement_timeout:, hnsw_ef_search:, sslmode:
      # @return [Hash] nil values left out
      #
      def self.connection_config(uri, **settings)
        parts = url_components(uri)
        {
          adapter: 'postgresql',
          host: parts[:host],
          port: parts[:port] || COMPONENT_DEFAULTS[:port],
          database: parts[:name],
          username: parts[:user],
          password: parts[:password],
          **settings,
          encoding: 'unicode',
          prepared_statements: false,
          advisory_locks: false
        }.compact
      end

      # ==========================================================================
      # Database Component Accessors
      # ==========================================================================
      #
      # These methods provide convenient access to database components.
      # Components are automatically reconciled at config load time:
      #   - If database.url exists: components are extracted and populated
      #   - If database.url is missing: it's built from components
      #
      # ==========================================================================

      # @return [String, nil] the database host
      def database_host
        database.host
      end

      # @return [Integer, nil] the database port
      def database_port
        database.port
      end

      # @return [String, nil] the database name
      def database_name
        database.name
      end

      # @return [String, nil] the database user
      def database_user
        database.user
      end

      # @return [String, nil] the database password
      def database_password
        database.password
      end

      def database_config
        url = database_url
        return {} unless url

        validate_database_name!
        # Coercion now merges env vars with SCHEMA defaults, so pool_size/timeout
        # are always available even when only HTM_DATABASE__URL is set
        Database.connection_config(URI.parse(url), pool: database.pool_size.to_i, timeout: database.timeout.to_i,
                                                   statement_timeout: database.statement_timeout&.to_i,
                                                   hnsw_ef_search: database.hnsw_ef_search&.to_i,
                                                   sslmode: database.sslmode)
      end

      def database_configured?
        filled?(database_url) || filled?(database.name)
      end

      # Database convenience methods
      def database_url
        url = database.url
        return url if url && !url.empty?

        build_database_url
      end

      # Validate that database is configured for the current environment
      #
      # @raise [HTM::ConfigurationError] if database is not configured
      # @return [true] if database is configured
      def validate_database!
        validate_environment!

        unless database_configured?
          raise HTM::ConfigurationError,
                "No database configured for environment '#{environment}'. " \
                "Set HTM_DATABASE__URL or HTM_DATABASE__NAME, " \
                "or add database.name to the '#{environment}:' section in your config."
        end

        true
      end

      # ==========================================================================
      # Database Naming Convention
      # ==========================================================================
      #
      # Database names MUST follow the convention: {service_name}_{environment}
      #
      # Examples:
      #   - htm_development
      #   - htm_test
      #   - htm_production
      #   - payroll_development
      #   - payroll_test
      #
      # This ensures:
      #   1. Database names are predictable and self-documenting
      #   2. Environment mismatches are impossible (exact match required)
      #   3. Service isolation (can't accidentally use another app's database)
      #
      # ==========================================================================

      # Returns the expected database name based on service.name and environment
      #
      # @return [String] expected database name in format "{service_name}_{environment}"
      #
      # @example
      #   config.service.name = "htm"
      #   HTM_ENV = "test"
      #   config.expected_database_name  # => "htm_test"
      #
      def expected_database_name
        "#{service_name}_#{environment}"
      end

      # Extract the actual database name from URL or config
      #
      # @return [String, nil] the database name
      def actual_database_name
        url = database&.url
        if url && !url.empty?
          # Parse database name from URL: postgresql://user@host:port/dbname
          uri = URI.parse(url) rescue nil
          return uri&.path&.sub(%r{^/}, '')
        end

        database&.name
      end

      # Validate that the database name follows the naming convention.
      # Runs before every connection (#database_config, HTM::Database), so
      # HTM never reads or writes another environment's database.
      #
      # Database names must be: {service_name}_{environment}
      #
      # @param actual [String, nil] the name to check (default: the configured one)
      # @raise [HTM::ConfigurationError] if database name doesn't match expected
      # @return [true] if database name is valid
      #
      # @example Valid configurations
      #   HTM_ENV=test, service.name=htm, database=htm_test        # OK
      #   HTM_ENV=production, service.name=payroll, database=payroll_production  # OK
      #
      # @example Invalid configurations (will raise)
      #   HTM_ENV=test, service.name=htm, database=htm_production  # Wrong environment
      #   HTM_ENV=test, service.name=htm, database=payroll_test    # Wrong service
      #   HTM_ENV=test, service.name=htm, database=mydb            # Wrong format
      #
      def validate_database_name!(actual = actual_database_name)
        expected = expected_database_name

        return true if actual == expected

        raise HTM::ConfigurationError,
              "Database name '#{actual}' does not match expected '#{expected}'.\n" \
              "Database names must follow the convention: {service_name}_{environment}\n  " \
              "Service name: #{service_name}\n  " \
              "Environment:  #{environment}\n  " \
              "Expected:     #{expected}\n  " \
              "Actual:       #{actual}\n\n" \
              "Either:\n  " \
              "- Set HTM_DATABASE__URL to point to '#{expected}'\n  " \
              "- Set HTM_DATABASE__NAME=#{expected}\n  " \
              "- Change HTM_ENV to match the database suffix\n  " \
              "- Remove database.name/url from a config file that applies to every environment " \
              "(such as ~/.config/htm/htm.yml), so the name is derived"
      end

      # Check if the database name matches the expected convention
      #
      # @return [Boolean] true if database name matches expected
      def valid_database_name?
        actual_database_name == expected_database_name
      end

      # ==========================================================================
      # Database URL/Components Parsing
      # ==========================================================================

      # Parse database URL into component hash
      #
      # @return [Hash, nil] parsed components or nil if no URL
      def parse_database_url
        url = database&.url
        return nil unless filled?(url)

        uri = URI.parse(url) rescue nil
        uri && Database.url_components(uri)
      end

      private

      # @return [Boolean] whether +value+ is neither nil nor empty
      def filled?(value) = !value.nil? && !value.empty?

      def build_database_url
        db = database
        name = db.name
        return nil unless filled?(name)

        sslmode = db.sslmode
        url = "postgresql://#{database_auth_segment}#{db.host}:#{db.port}/#{name}"
        url += "?sslmode=#{sslmode}" if filled?(sslmode)
        url
      end

      def database_auth_segment
        db = database
        user = db.user
        return '' unless filled?(user)

        password = db.password
        encoded_user = URI.encode_uri_component(user)
        return "#{encoded_user}@" unless filled?(password)

        "#{encoded_user}:#{URI.encode_uri_component(password)}@"
      end

      # ==========================================================================
      # Database Configuration Reconciliation
      # ==========================================================================
      #
      # Ensures database.url and database.* components are synchronized:
      #
      # 1. If database.url exists:
      #    - Extract all components from the URL
      #    - For each component: if config has a different value → ERROR
      #    - For each component: if config is missing → populate from URL
      #
      # 2. If database.url is missing but components exist:
      #    - Verify minimum required components (at least database.name)
      #    - Build and set database.url from components
      #    - If insufficient components → ERROR
      #
      # This runs automatically at config load time via on_load callback.
      #
      # ==========================================================================

      def reconcile_database_config
        url = database&.url
        has_url = url && !url.empty?

        if has_url
          reconcile_from_url
        else
          reconcile_from_components
        end
      end

      def reconcile_from_url
        url_components = parse_database_url
        return unless url_components

        # URL is the source of truth - populate all components from it
        # This overwrites any values from config files (they're just defaults)
        %i[host port name user password sslmode].each do |component|
          url_value = url_components[component]
          next if url_value.nil?

          database.send("#{component}=", url_value)
        end
      end

      def reconcile_from_components
        # Check what components we have
        has_name = filled?(database&.name)

        # If no database config at all, that's fine - might not need database
        # Just return without error; validate_database! will catch if needed later
        return unless has_name || has_any_database_component?

        # If name is missing, auto-generate from service.name and environment
        # Format: {service_name}_{environment} (e.g., "htm_development")
        unless has_name
          database.name = expected_database_name
        end

        # Use defaults for host/port if not set
        database.host = COMPONENT_DEFAULTS[:host] unless filled?(database.host)
        database.port = COMPONENT_DEFAULTS[:port] if database.port.nil?

        # Build and set the URL
        database.url = build_database_url
      end

      def has_any_database_component?
        db = database
        %i[host port user password].any? { custom_component?(it, db.public_send(it)) }
      end

      # @return [Boolean] whether +value+ of +component+ is set to something other than its default
      def custom_component?(component, value) = !value.to_s.empty? && value != COMPONENT_DEFAULTS[component]
    end
  end
end
