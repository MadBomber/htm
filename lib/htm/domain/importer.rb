# frozen_string_literal: true

require_relative 'records'
require_relative 'definitions'
require_relative 'source'

class HTM
  module Domain
    # What a reader of one published format is.
    #
    # An importer is any object whose call(file, as:, **options) returns the
    # records of a file, as an Enumerable:
    #
    #   as: :vocabulary - Term records, for a tag vocabulary
    #   as: :authority  - AuthorityRecord records, for entity identifiers
    #   as: :profile    - TypeDef and PredicateDef records, for a draft profile
    #
    # HTM::Domain.register_importer adds one. The bundled importers extend
    # this module and define a method for each of the three they can supply.
    module Importer
      KINDS = %i[vocabulary authority profile].freeze

      # @param file [String, Pathname] a downloaded standard
      # @param as [Symbol, String] one of KINDS
      # @param options [Hash] what the importer's own method for +as+ takes
      # @return [Enumerable<Term, AuthorityRecord, TypeDef, PredicateDef>]
      # @raise [HTM::DomainError] when the format cannot supply +as+, or the file is not usable
      def call(file, as:, **)
        kind = supplies.find { it == as.to_sym }
        return public_send(kind, file, **) if kind

        raise HTM::DomainError, "The #{name.split('::').last} importer supplies #{supplies.join(' and ')}, not #{as}"
      end

      # @return [Array<Symbol>] the KINDS this importer can supply
      def supplies = KINDS & singleton_methods
    end
  end
end
