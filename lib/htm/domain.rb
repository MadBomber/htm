# frozen_string_literal: true

require_relative 'errors'
require_relative 'domain/definitions'
require_relative 'domain/checks'
require_relative 'domain/profile'
require_relative 'domain/library'
require_relative 'domain/active'

class HTM
  # Domain profiles: what a field of discourse talks about (ADR-022).
  #
  # A profile is one YAML file naming the entity types of a field, the
  # predicates that may relate them, and optionally the tag vocabulary and the
  # entity authorities the field uses. The profiles named in domain.profiles
  # (default: the bundled "general") are active and merged into one; the
  # entity types HTM extracts come from them.
  #
  # Predicates are loaded, checked and answered for, but nothing extracts
  # relations yet: ADR-021 is not built.
  #
  # The methods here answer for the active profiles of HTM.config; a Library
  # answers for any directory.
  #
  # @example
  #   HTM::Domain.entity_types.map(&:name)          # => ["person", "organization", ...]
  #   HTM::Domain.allows?(:person, :works_for, :organization)  # => true
  #   HTM::Domain.validate("domains/law.yml").errors           # => []
  #
  module Domain
    @merged = {}

    class << self
      # @return [HTM::Domain::Active] the profiles HTM.config names, merged
      def active = HTM.config.active_domain

      # @return [Array<TypeDef>] the entity types of the active profiles
      def entity_types = active.entity_types

      # @return [Array<PredicateDef>] the predicates of the active profiles
      def predicates = active.predicates

      # @param name [String, Symbol]
      # @return [PredicateDef, nil] nil when no active profile has it
      def predicate(name) = active.predicate(name)

      # @see HTM::Domain::Active#allows?
      def allows?(subject_type, predicate, object_type) = active.allows?(subject_type, predicate, object_type)

      # The profiles that can be activated: the bundled ones and those in the user directory
      #
      # @param path [String, nil] the user directory
      # @return [HTM::Domain::Library]
      def library(path = HTM.config.domain_path) = Library.new(path:)

      # Check a profile file without activating it
      #
      # @param file [String, Pathname]
      # @return [HTM::Domain::Checks::Report] errors: and warnings:, Arrays of String
      def validate(file) = Checks.report(Library.read(file))

      # The named profiles merged, read from their files once per process
      #
      # @param names [Array<String>] in order: the first description of a name wins
      # @param path [String, nil] the user directory
      # @return [HTM::Domain::Active]
      # @raise [HTM::DomainError] for an unknown or invalid profile
      def merged(names, path: nil)
        @merged[[names, path]] ||= Active.new(library(path).then { |library| names.map { library.profile(it) } })
      end

      # Forget the profiles read so far, so that edited files are read again
      #
      # @return [void]
      def reload! = @merged.clear
    end
  end
end
