# frozen_string_literal: true

require 'yaml'

class HTM
  class Config
    # Type coercion run when the config loads: nested values from env vars
    # (HTM_PROPOSITION__MIN_WORDS=3) arrive as Strings and provider sections
    # from YAML as Hashes. Every nested setting whose bundled default
    # (lib/htm/config/defaults.yml) is an Integer, Float or boolean is turned
    # into that type, so the rest of HTM never compares an Integer with "3".
    module Coercion
      # String spellings accepted for boolean settings
      BOOLEAN_STRINGS = {
        'true' => true, '1' => true, 'yes' => true, 'on' => true,
        'false' => false, '0' => false, 'no' => false, 'off' => false
      }.freeze

      # Provider sections that hold credentials
      PROVIDER_SECTIONS = %i[openai anthropic gemini azure lms apfel huggingface openrouter bedrock deepseek].freeze

      # A nested setting with a typed default: the sections leading to it,
      # its key and its bundled default
      TypedSetting = Data.define(:path, :key, :default) do
        # @return [String] the env var that sets it, e.g. HTM_PROPOSITION__MIN_WORDS
        def env_var = "HTM_#{[*path, key].map(&:upcase).join('__')}"

        # @param value [Object] the configured value
        # @return [Object] value as the default's type; non-Strings unchanged
        # @raise [ArgumentError] for a String that is not of that type
        def convert(value)
          return value unless value.is_a?(String)

          text = value.strip
          case default
          when Integer then Integer(text, 10)
          when Float   then Float(text)
          else Coercion::BOOLEAN_STRINGS.fetch(text.downcase) { raise ArgumentError, "not a boolean: #{value.inspect}" }
          end
        end

        # Convert this setting in +config+, when its section exists
        #
        # @param config [HTM::Config]
        # @return [void]
        # @raise [HTM::ConfigurationError] naming the env var when the value is not of the setting's type
        def apply_to(config)
          section = Coercion.section_at(config, path) or return

          Coercion.convert_in_place(section, key, method(:convert))
        rescue ArgumentError, TypeError => e
          raise HTM::ConfigurationError, "#{env_var} must be #{type_name} like #{default.inspect} (#{e.message})"
        end

        # @return [String] "an Integer", "a Float" or "a boolean"
        def type_name
          case default
          when Integer then "an Integer"
          when Float then "a Float"
          else "a boolean"
          end
        end
      end

      # Every nested setting whose default is an Integer, Float or boolean
      #
      # @param defaults [Hash] the bundled defaults section (String keys)
      # @param path [Array<Symbol>] sections above +defaults+
      # @return [Array<TypedSetting>]
      def self.typed_settings(defaults, path = [])
        defaults.flat_map do |name, default|
          key = name.to_sym
          case default
          when Hash then typed_settings(default, [*path, key])
          when Integer, Float, true, false then path.empty? ? [] : [TypedSetting.new(path:, key:, default:)]
          else []
          end
        end
      end

      # The bundled defaults' typed nested settings, read once
      #
      # @param defaults_path [String] lib/htm/config/defaults.yml
      # @return [Array<TypedSetting>]
      def self.bundled_typed_settings(defaults_path)
        @bundled_typed_settings ||= typed_settings(
          YAML.load_file(defaults_path, aliases: true, permitted_classes: [Symbol]).fetch('defaults')
        ).freeze
      end

      # Replace a section value with its converted form, leaving the section
      # untouched when conversion changes nothing (so absent keys stay absent)
      #
      # @param section [MywayConfig::ConfigSection, Hash]
      # @param key [Symbol]
      # @param converter [#call] e.g. setting.method(:convert)
      # @return [void]
      def self.convert_in_place(section, key, converter)
        value = section[key]
        converted = converter.call(value)
        section[key] = converted unless converted.equal?(value)
      end

      # The section at +path+ below +config+, or nil when one is missing
      #
      # @param config [HTM::Config]
      # @param path [Array<Symbol>] e.g. [:robots, :archivist]
      # @return [MywayConfig::ConfigSection, Hash, nil]
      def self.section_at(config, path)
        top, *rest = path
        rest.reduce(config.public_send(top)) { |section, key| section && section[key] }
      end

      # Turn provider sections that arrived as Hashes into ConfigSections,
      # so providers.openai.api_key works for every source
      #
      # @param sections [MywayConfig::ConfigSection, Object] the providers section
      # @return [void]
      def self.wrap_provider_hashes(sections)
        return unless sections.is_a?(MywayConfig::ConfigSection)

        PROVIDER_SECTIONS.each do |provider|
          value = sections[provider]
          sections[provider] = MywayConfig::ConfigSection.new(value) if value.is_a?(Hash)
        end
      end

      def coerce_nested_types
        Coercion.wrap_provider_hashes(providers)
        coerce_typed_settings
      end

      # @raise [HTM::ConfigurationError] naming the env var whose value is not of its setting's type
      def coerce_typed_settings
        Coercion.bundled_typed_settings(self.class.defaults_path).each { it.apply_to(self) }
      end
    end
  end
end
