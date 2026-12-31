# frozen_string_literal: true

require_relative 'importer'
require_relative 'importers/linkml'
require_relative 'importers/mesh'
require_relative 'importers/obo'
require_relative 'importers/schema_org'
require_relative 'importers/semantic_network'
require_relative 'importers/skos'
require_relative 'importers/tsv'

class HTM
  module Domain
    # The readers of published formats, by name. Each returns the same plain
    # records (see Importer), so what stores them does not know the format.
    module Importers
      BUNDLED = {
        linkml: Linkml, mesh: Mesh, obo: Obo, schema_org: SchemaOrg, skos: Skos, tsv: Tsv, umls: SemanticNetwork
      }.freeze

      @custom = {}

      class << self
        # @return [Hash{Symbol => #call}] every importer, a custom one in place of a bundled one of its name
        def all = BUNDLED.merge(@custom)

        # @param name [Symbol, String]
        # @return [#call]
        # @raise [HTM::DomainError] listing the names, when there is no such importer
        def fetch(name)
          all.fetch(name.to_sym) do
            raise HTM::DomainError, "Unknown import format #{name.to_s.inspect} (known: #{all.keys.sort.join(', ')})"
          end
        end

        # @param name [Symbol, String]
        # @param importer [#call] see Importer
        # @return [void]
        # @raise [HTM::DomainError] when it cannot be called
        def register(name, importer)
          importer.public_method(:call)
          @custom[name.to_sym] = importer
        rescue NameError
          raise HTM::DomainError, "Importer #{name} must respond to call(file, as:, **options)"
        end

        # Take a custom importer out again
        #
        # @param name [Symbol, String]
        # @return [void]
        def unregister(name) = @custom.delete(name.to_sym)
      end
    end
  end
end
