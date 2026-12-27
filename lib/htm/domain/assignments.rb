# frozen_string_literal: true

class HTM
  module Domain
    # Which profiles each namespace uses: those stored for it with
    # HTM::Domain.assign, else those of domain.namespaces, else those of
    # domain.profiles
    module Assignments
      TABLE = :namespace_domains
      # Fiber storage of {hold}
      STORAGE = :htm_domains

      class << self
        # @param namespace [String]
        # @param config [HTM::Config] what a namespace with nothing stored uses
        # @return [Array<String>] profile names
        def profiles(namespace, config = HTM.config)
          (Fiber[STORAGE] || {})[namespace] ||= look_up(namespace, config)
        end

        # Let the block see one answer for a namespace, whatever is assigned
        # meanwhile. A job checks the answer of a model, and stamps the node,
        # with the domain it asked the model with.
        #
        # @return [Object] what the block returns
        def hold
          previous = Fiber[STORAGE]
          Fiber[STORAGE] = {}
          yield
        ensure
          Fiber[STORAGE] = previous
        end

        # {hold} for work that may be part of a job, which then keeps the
        # job's answer. Use it around work on many entities or texts, so that
        # the database is asked once and not for each.
        #
        # @return [Object] what the block returns
        def keep(&) = Fiber[STORAGE] ? yield : hold(&)

        # Look again whether the table is there
        #
        # @return [void]
        def reset! = @migrated = nil

        # @param config [HTM::Config]
        # @return [Hash{String => Array<String>}] namespace => profile names,
        #   for every namespace that has its own, sorted by name
        def all(config = HTM.config) = config.domain_namespaces.merge(stored).sort.to_h

        # @return [Hash{String => Array<String>}] those in the database; {} before the migration
        def stored
          db = HTM.db
          migrated?(db) ? db[TABLE].select_hash(:namespace, :profiles).transform_values(&:to_a) : {}
        end

        # @param namespace [String]
        # @param profiles [Array<String>]
        # @return [void]
        def store(namespace, profiles)
          names  = Sequel.pg_array(profiles, :text)
          update = { profiles: names, updated_at: Sequel::CURRENT_TIMESTAMP }
          HTM.db[TABLE].insert_conflict(target: :namespace, update:).insert(namespace:, profiles: names)
        end

        # @param namespace [String]
        # @return [Integer] rows deleted
        def remove(namespace) = HTM.db[TABLE].where(namespace:).delete

        # What is wrong with the stored assignments, e.g. a profile whose file is gone
        #
        # @yieldparam profiles [Array<String>]
        # @yieldreturn [Object] raises HTM::DomainError for profiles that cannot be used
        # @return [Hash{String => String}] namespace => problem; {} before the migration
        def problems
          stored.filter_map do |namespace, profiles|
            yield profiles
            nil
          rescue HTM::DomainError => e
            [namespace, e.message]
          end.to_h
        end

        private

        def look_up(namespace, config)
          stored_for(namespace) || config.domain_namespaces.fetch(namespace) { config.domain_profiles }
        end

        # @return [Array<String>, nil]
        def stored_for(namespace)
          db = database
          return unless db && migrated?(db)

          db[TABLE].where(namespace:).get(:profiles)&.to_a
        end

        # Whether the database has the table: not after an upgrade, until
        # `htm db migrate` has run. Once it has, it is not asked again.
        #
        # @param db [Sequel::Database]
        # @return [Boolean]
        def migrated?(db)
          return true if @migrated.equal?(db)

          found = db.get(Sequel.function(:to_regclass, TABLE.to_s).cast(String).as(:found))
          @migrated = db if found
          !found.nil?
        end

        # Texts can be read without a database (HTM.extract_entities), so
        # having none is not an error. Losing the one there was is: the
        # query then raises, and no job goes on with the wrong domain.
        #
        # @return [Sequel::Database, nil]
        def database
          HTM.db if HTM.config.database_configured?
        rescue Sequel::DatabaseConnectionError => e
          HTM.logger.debug "Domain: no database, using the configured domain: #{e.message}"
          nil
        end
      end
    end
  end
end
