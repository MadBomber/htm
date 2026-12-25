# frozen_string_literal: true

class HTM
  module Domain
    # Whether a value in a profile file is of the kind its key needs. nil (a
    # key left out) is fine wherever the key is optional.
    module Values
      # How profiles, vocabularies and authorities are named; a profile's is also its file's name
      NAME = /\A[a-z0-9][a-z0-9_-]*\z/
      # How entity types and predicates are named
      TERM = /\A[a-z][a-z0-9_]*\z/
      # The keys of a tag_vocabulary written as a mapping => the check of each
      TAG_SOURCE_KEYS = { 'name' => :name?, 'max_depth' => :depth?, 'stop' => :list? }.freeze
      # The same for an entry of authorities
      AUTHORITY_KEYS = { 'name' => :name?, 'case_sensitive' => :flag? }.freeze

      module_function

      # @return [Boolean] a required profile name
      def name?(value) = value.is_a?(String) && value.match?(NAME)

      # @return [Boolean] an optional name
      def optional_name?(value) = value.nil? || name?(value)

      # @return [Boolean] an optional name, or a mapping of a name with a maximum depth and a stop list
      def tag_source?(value)
        value.is_a?(Hash) ? mapping?(value, TAG_SOURCE_KEYS) : optional_name?(value)
      end

      # @return [Boolean] an optional list of authorities, each a name or a mapping of a name with its setting
      def authorities?(value)
        value.nil? || (value.is_a?(Array) && value.all? { it.is_a?(Hash) ? mapping?(it, AUTHORITY_KEYS) : name?(it) })
      end

      # @param value [Hash]
      # @param checks [Hash{String => Symbol}] the known keys => the check of each
      # @return [Boolean] a mapping with only known keys and usable values
      def mapping?(value, checks)
        (value.keys - checks.keys).empty? && checks.all? { |key, check| public_send(check, value[key]) }
      end

      # @return [Boolean] an optional number of levels
      def depth?(value) = value.nil? || (value.is_a?(Integer) && value.positive?)

      # @return [Boolean] an optional list of texts
      def list?(value) = value.nil? || (value.is_a?(Array) && value.all?(String))

      # @return [Boolean] a required entity type or predicate name
      def term?(value) = value.is_a?(String) && value.match?(TERM)

      # @return [Boolean] a required list of at least one String
      def terms?(value) = value.is_a?(Array) && value.any? && value.all?(String)

      # @return [Boolean] optional text
      def text?(value) = value.nil? || value.is_a?(String)

      # @return [Boolean] optional text, or a list of texts
      def texts?(value) = text?(value) || (value.is_a?(Array) && value.all?(String))

      # @return [Boolean] an optional true or false
      def flag?(value) = [nil, true, false].include?(value)

      # @return [Boolean] an optional list of mappings
      def entries?(value) = value.nil? || (value.is_a?(Array) && value.all?(Hash))
    end
  end
end
