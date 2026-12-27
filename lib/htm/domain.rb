# frozen_string_literal: true

require_relative 'errors'
require_relative 'namespace'
require_relative 'query_cache'
require_relative 'domain/definitions'
require_relative 'domain/tag_source'
require_relative 'domain/authority_source'
require_relative 'domain/frontmatter_rule'
require_relative 'domain/annotator_source'
require_relative 'domain/checks'
require_relative 'domain/profile'
require_relative 'domain/library'
require_relative 'domain/active'
require_relative 'domain/assignments'
require_relative 'domain/drift'
require_relative 'domain/importers'
require_relative 'domain/draft'

class HTM
  # Domain profiles: what a field of discourse talks about (ADR-022).
  #
  # A profile is one YAML file naming the entity types of a field, the
  # predicates that may relate them, and optionally the tag vocabulary and the
  # entity authorities the field uses. The profiles named in domain.profiles
  # (default: the bundled "general") are active and merged into one; the
  # entity types HTM extracts come from them. A namespace can have profiles of
  # its own ({assign}), which are then the active ones for all that is done in
  # it, background jobs included.
  #
  # Predicates are loaded, checked and answered for, but nothing extracts
  # relations yet: ADR-021 is not built.
  #
  # The methods here answer for the current namespace; a Library
  # answers for any directory.
  #
  # @example
  #   HTM::Domain.entity_types.map(&:name)          # => ["person", "organization", ...]
  #   HTM::Domain.allows?(:person, :works_for, :organization)  # => true
  #   HTM::Domain.validate("domains/law.yml").errors           # => []
  #   HTM::Domain.assign("down-syndrome", %w[biomedical])      # this namespace only
  #
  module Domain
    @merged = {}

    class << self
      # @param config [HTM::Config]
      # @return [HTM::Domain::Active] the profiles of the current namespace, merged
      # @raise [HTM::DomainError] for an unknown or invalid profile
      def active(config = HTM.config) = self.for(HTM::Namespace.home, config)

      # @param namespace [String]
      # @param config [HTM::Config] what a namespace that was assigned nothing uses
      # @return [HTM::Domain::Active] the profiles of the namespace, merged
      # @raise [HTM::DomainError] for an unknown or invalid profile
      # @raise [HTM::ValidationError] for an invalid name
      def for(namespace, config = HTM.config)
        merged(Assignments.profiles(HTM::Namespace.name!(namespace), config), path: config.domain_path)
      end

      # Give a namespace its own domain, for every process that uses the
      # database, from now on. It takes the place of an earlier one, and need
      # not hold anything yet. What the namespace already holds is not
      # changed; the answer says what no longer fits.
      #
      # @param namespace [String]
      # @param profiles [Array<String>, String] profile names, in order: the
      #   first description of a name wins
      # @return [HTM::Domain::Drift]
      # @raise [HTM::DomainError] for an unknown or invalid profile, or none; nothing is stored
      # @raise [HTM::ValidationError] for an invalid name
      def assign(namespace, profiles)
        name  = HTM::Namespace.name!(namespace)
        names = Array(profiles).map(&:to_s).uniq
        raise HTM::DomainError, "No domain profile given for namespace #{name.inspect}" if names.empty?

        merged(names, path: HTM.config.domain_path)
        Assignments.store(name, names)
        changed(name)
      end

      # Take back what {assign} stored: the configured domain applies again
      #
      # @param namespace [String]
      # @return [HTM::Domain::Drift]
      def unassign(namespace)
        name = HTM::Namespace.name!(namespace)
        Assignments.remove(name)
        changed(name)
      end

      # @return [Hash{String => Array<String>}] the namespaces with a domain of
      #   their own, assigned or in domain.namespaces => profile names
      def assigned = Assignments.all

      # @param namespace [String]
      # @return [HTM::Domain::Drift] what it holds from under another domain
      def drift(namespace) = Drift.of(namespace)

      # Log every stored assignment that cannot be used. One of them does not
      # keep the other namespaces from working, so nothing is raised.
      #
      # @return [Hash{String => String}] namespace => problem
      def report_problems
        path = HTM.config.domain_path
        Assignments.problems { merged(it, path:) }.each do |namespace, problem|
          HTM.logger.error "Domain of namespace #{namespace.inspect} cannot be used: #{problem}"
        end
      end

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

      # Add a reader for a format HTM does not know, or replace a bundled one
      #
      # @param name [Symbol, String]
      # @param importer [#call] call(file, as:, **options) returning records; see Importer
      # @return [void]
      # @raise [HTM::DomainError] when it cannot be called
      def register_importer(name, importer) = Importers.register(name, importer)

      # Read a published standard; nothing is stored
      #
      # @param format [Symbol, String] a name of Importers.all
      # @param file [String, Pathname]
      # @param as [Symbol, String] :vocabulary, :authority or :profile
      # @param options [Hash] the importer's own options
      # @return [Enumerable<Term, AuthorityRecord, TypeDef, PredicateDef>]
      # @raise [HTM::DomainError]
      def read_standard(format, file, as:, **) = Importers.fetch(format).call(file, as:, **)

      # A published schema as the text of a draft profile, for a person to
      # cut down and save. Nothing is written or activated.
      #
      # @param format [Symbol, String]
      # @param file [String, Pathname]
      # @param name [String] what the profile will be called
      # @param options [Hash] the importer's own options
      # @return [String] YAML
      # @raise [HTM::DomainError]
      def draft_profile(format, file, name:, **)
        Draft.yaml(read_standard(format, file, as: :profile, **), name:, source: File.basename(file))
      end

      # Forget the profiles read so far, so that edited files are read again
      #
      # @return [void]
      def reload!
        Assignments.reset!
        @merged.clear
      end

      private

      # Hybrid search matches tags by the domain, so earlier results are stale
      #
      # @param namespace [String]
      # @return [HTM::Domain::Drift]
      def changed(namespace)
        HTM::QueryCache.expire_searches
        drift(namespace)
      end
    end
  end
end
