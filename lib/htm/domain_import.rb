# frozen_string_literal: true

require_relative 'authority'
require_relative 'vocabulary'

class HTM
  # Loads a downloaded standard into the database (`htm domains import`)
  #
  # The file is read by the importer of its format (HTM::Domain::Importers),
  # which knows nothing of the database; what stores the records knows
  # nothing of the format. HTM downloads nothing itself.
  #
  # @example
  #   HTM::DomainImport.run(:mesh, "desc2026.gz", as: :vocabulary, name: "mesh").to_h
  #   # => { vocabulary: "mesh", read: 31110, inserted: 31110, updated: 0, unchanged: 0, absent: 0 }
  #
  module DomainImport
    # What stores each kind of record
    STORES = { vocabulary: Vocabulary, authority: Authority }.freeze

    module_function

    # @param format [Symbol, String] a name of HTM::Domain::Importers.all
    # @param file [String, Pathname]
    # @param as [Symbol, String] what to load it as: a key of STORES
    # @param name [String, Symbol] what it will be called
    # @param options [Hash] the importer's own options
    # @return [#to_h] what was stored
    # @raise [HTM::DomainError]
    def run(format, file, as:, name:, **)
      store = STORES.fetch(as.to_sym) do
        raise HTM::DomainError, "Cannot load a #{as} into the database (possible: #{STORES.keys.join(', ')}); " \
                                'HTM::Domain.draft_profile turns a schema into a draft profile'
      end
      store.store(name, Domain.read_standard(format, file, as:, **))
    end
  end
end
