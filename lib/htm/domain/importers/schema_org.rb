# frozen_string_literal: true

require 'json'

class HTM
  module Domain
    module Importers
      # RDFS as JSON-LD, the way schema.org publishes its vocabulary
      #
      # Classes become entity types and properties become predicates. A range
      # that is a data type (Text, Number, Date) is not an entity and is left
      # out, so a property that holds only plain values has no object types.
      module SchemaOrg
        extend Importer

        SUBJECT = 'schema:domainIncludes'
        OBJECT  = 'schema:rangeIncludes'
        # Literals, and the class of the data types itself
        DATA_TYPE = 'schema:DataType'

        module_function

        # @param file [String, Pathname]
        # @return [Array<TypeDef, PredicateDef>]
        # @raise [HTM::DomainError] when the file is not such a JSON-LD graph
        def profile(file)
          graph   = graph(file)
          classes = of_kind(graph, 'rdfs:Class').reject { |_, entry| data_type?(entry, graph) }
          ids     = classes.keys
          classes.map { |id, entry| TypeDef.new(name: local_name(id), description: text(entry['rdfs:comment']), same_as: [id]) } +
            of_kind(graph, 'rdf:Property').map { |id, entry| predicate(id, entry, ids) }
        end

        # @param id [String] "schema:worksFor"
        # @param entry [Hash]
        # @param classes [Array<String>] ids of the entity types
        # @return [PredicateDef]
        def predicate(id, entry, classes)
          subject, object = [SUBJECT, OBJECT].map { |key| (ids(entry[key]) & classes).map { local_name(it) } }
          PredicateDef.new(name: local_name(id), description: text(entry['rdfs:comment']), same_as: [id],
                           signatures: [Signature.new(subject:, object:)])
        end

        # @param graph [Hash{String => Hash}]
        # @param kind [String] an @type
        # @return [Hash{String => Hash}] the entries of that kind
        def of_kind(graph, kind) = graph.select { |_, entry| Array(entry['@type']).include?(kind) }

        # @param entry [Hash] a class
        # @param graph [Hash{String => Hash}]
        # @return [Boolean] whether it is a data type or below one
        def data_type?(entry, graph)
          seen  = []
          queue = [entry]
          until queue.empty?
            id = queue.first['@id']
            return true if id == DATA_TYPE || Array(queue.shift['@type']).include?(DATA_TYPE)

            seen << id
            queue.concat((ids(graph.dig(id, 'rdfs:subClassOf')) - seen).filter_map { graph[it] })
          end
          false
        end

        # @param value [Hash, Array<Hash>, nil] one {"@id": ...} or several
        # @return [Array<String>]
        def ids(value) = [value].flatten.compact.filter_map { it['@id'] }

        # @param value [String, Hash, nil] text, or {"@language": ..., "@value": ...}
        # @return [String, nil]
        def text(value) = value.is_a?(Hash) ? value['@value'] : value

        # @param id [String] "schema:PostalAddress"
        # @return [String] "postal_address"
        def local_name(id) = Slug.term(id.split(%r{[:/#]}).last)

        # @param file [String, Pathname]
        # @return [Hash{String => Hash}] the graph's entries by id
        # @raise [HTM::DomainError]
        def graph(file)
          entries = Source.stream(file) { JSON.parse(it.read) }.then { it['@graph'] if it.is_a?(Hash) }
          return entries.grep(Hash).to_h { [it['@id'], it] } if entries.is_a?(Array)

          raise HTM::DomainError, "#{file} is not a JSON-LD vocabulary: it has no @graph"
        rescue JSON::ParserError => e
          raise HTM::DomainError, "Cannot read #{file}: #{e.message[0, 200]}"
        end
      end
    end
  end
end
