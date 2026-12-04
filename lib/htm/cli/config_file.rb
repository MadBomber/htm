# frozen_string_literal: true

class HTM
  class CLI < Thor
    # Applies a YAML config file (the -c/--config option) to HTM.config: its
    # defaults section merged with the current environment's section.
    module ConfigFile
      module_function

      # Nested config sections a config file may set
      SECTIONS = %i[
        database service embedding tag proposition chunking
        circuit_breaker relevance job providers
      ].freeze

      # Apply the file at +path+ once; later calls with the same path do nothing
      #
      # @param path [String]
      # @return [void]
      #
      def load(path)
        return if @loaded == path

        require_relative "../../htm"
        abort "Error: Config file not found: #{path}" unless File.exist?(path)

        env = HTM::Config.env.to_sym
        apply(for_env(read(path), env))
        @loaded = path
        $stderr.puts "Loaded configuration from: #{path} (#{env})" # rubocop:disable Style/StderrPuts -- warn is silent once HTM loads
      end

      # A YAML config file as a symbol-keyed hash (empty when the file is)
      def read(path)
        require "yaml"
        YAML.safe_load_file(path, permitted_classes: [Symbol], symbolize_names: true, aliases: true) || {}
      end

      # The defaults section merged with the environment's overrides
      def for_env(data, env) = deep_merge(data[:defaults] || {}, data[env] || {})

      def deep_merge(base, override)
        base.merge(override) do |_key, old_val, new_val|
          if old_val.is_a?(Hash) && new_val.is_a?(Hash)
            deep_merge(old_val, new_val)
          else
            new_val.nil? ? old_val : new_val
          end
        end
      end

      def apply(config)
        HTM.configure do |htm_config|
          SECTIONS.each { apply_section(htm_config, it, config[it]) }
          apply_scalars(htm_config, config)
        end
      end

      # Top-level settings: week_start, connection_timeout and log_level when
      # given, telemetry_enabled when not nil (false turns it off)
      def apply_scalars(htm_config, config)
        settings  = config.slice(:week_start, :connection_timeout, :log_level).select { |_, value| value }
        telemetry = config[:telemetry_enabled]
        settings[:telemetry_enabled] = telemetry unless telemetry.nil?
        assign_values(htm_config, settings)
      end

      def apply_section(htm_config, name, values)
        return unless values.is_a?(Hash)

        section = htm_config.send(name)
        values.each do |key, value|
          next if value.nil?

          # Nested sections such as providers.openai
          value.is_a?(Hash) ? assign_values(section.send(key), value) : section.send("#{key}=", value)
        end
      end

      # Call target.key = value for each non-nil value
      def assign_values(target, values)
        values.each { |key, value| target.send("#{key}=", value) unless value.nil? }
      end
    end
  end
end
