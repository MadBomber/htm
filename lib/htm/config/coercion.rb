# frozen_string_literal: true

class HTM
  class Config
    # Type coercion run when the config loads: nested values from env vars
    # and YAML arrive as Strings or Hashes and are turned into the types
    # the rest of HTM reads
    module Coercion
      # String spellings accepted for nested boolean env vars
      BOOLEAN_STRINGS = {
        'true' => true, '1' => true, 'yes' => true, 'on' => true,
        'false' => false, '0' => false, 'no' => false, 'off' => false
      }.freeze

      # Provider sections that hold credentials
      PROVIDER_SECTIONS = %i[openai anthropic gemini azure lms apfel huggingface openrouter bedrock deepseek].freeze

      # Database settings that must be Integers
      DATABASE_INTEGERS = %i[port pool_size timeout statement_timeout].freeze

      # @param value [Object] a setting value
      # @return [Integer, Object] the value as an Integer, or nil/Integer values unchanged
      def self.to_integer(value) = value.nil? || value.is_a?(Integer) ? value : value.to_i

      # @param value [Object] a setting value
      # @return [Boolean, Object] true/false for a known boolean spelling, else the value unchanged
      def self.to_boolean(value)
        return value unless value.is_a?(String)

        BOOLEAN_STRINGS.fetch(value.strip.downcase, value)
      end

      # Replace a section value with its converted form, leaving the section
      # untouched when conversion changes nothing (so absent keys stay absent)
      #
      # @param section [MywayConfig::ConfigSection]
      # @param key [Symbol]
      # @param converter [#call] e.g. Coercion.method(:to_integer)
      # @return [void]
      def self.convert_in_place(section, key, converter)
        value = section[key]
        converted = converter.call(value)
        section[key] = converted unless converted.equal?(value)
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
        coerce_provider_sections
        coerce_database_integers
        coerce_booleans
      end

      # Nested boolean settings, as section => key
      BOOLEAN_SETTINGS = { proposition: :enabled, event_time: :infer }.freeze

      # Nested env vars (HTM_PROPOSITION__ENABLED=false) arrive as strings;
      # "false" is truthy, so map the common spellings to real booleans.
      def coerce_booleans
        BOOLEAN_SETTINGS.each do |name, key|
          section = public_send(name) or next

          Coercion.convert_in_place(section, key, Coercion.method(:to_boolean))
        end
      end

      def coerce_provider_sections
        Coercion.wrap_provider_hashes(providers)
      end

      def coerce_database_integers
        section = database or return

        to_integer = Coercion.method(:to_integer)
        DATABASE_INTEGERS.each { Coercion.convert_in_place(section, it, to_integer) }
      end
    end
  end
end
