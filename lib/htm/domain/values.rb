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

      module_function

      # @return [Boolean] a required profile name
      def name?(value) = value.is_a?(String) && value.match?(NAME)

      # @return [Boolean] an optional name
      def optional_name?(value) = value.nil? || name?(value)

      # @return [Boolean] an optional list of names
      def names?(value) = value.nil? || (value.is_a?(Array) && value.all? { name?(it) })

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
