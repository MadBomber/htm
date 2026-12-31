# frozen_string_literal: true

class HTM
  module Domain
    module Importers
      # The UMLS Semantic Network's relation files: SRSTR (597 stated triples)
      # or SRSTRE2 (6,217 with inheritance), a "Type|relation|Type|" per line
      module SemanticNetwork
        extend Importer

        # The relation between a type and the type above it; a profile has no type hierarchy
        HIERARCHY = 'isa'
        # Subject type, relation, object type; the object may be empty (a top type, or a blocked relation)
        LINE = /\A([^|\t]+)\|([a-z_ -]+)\|([^|\t]*)\|/

        module_function

        # @param file [String, Pathname] SRSTR or SRSTRE2
        # @return [Array<TypeDef, PredicateDef>] a predicate has a signature per object type, so none is widened
        # @raise [HTM::DomainError] when no line is a triple
        def profile(file)
          stated, hierarchy = triples(file).partition { |_, relation, _| relation != HIERARCHY }
          raise HTM::DomainError, "#{file} has no Type|relation|Type lines" if stated.empty?

          type_names(stated, hierarchy).map { TypeDef.new(name: Slug.term(it), same_as: ["umls:#{it}"]) } +
            stated.group_by { |_, relation, _| relation }.map { |relation, rows| predicate(relation, rows) }
        end

        # Every semantic type, also one that only the hierarchy names. The
        # relations have a hierarchy too; their names are lowercase.
        #
        # @param stated [Array<Array(String, String, String)>]
        # @param hierarchy [Array<Array(String, String, String)>]
        # @return [Array<String>]
        def type_names(stated, hierarchy)
          (stated + hierarchy).flat_map { |subject, _, object| [subject, object] }.grep(/\A[A-Z]/).uniq
        end

        # @param file [String, Pathname]
        # @return [Array<Array(String, String, String)>] subject type, relation, object type
        # @raise [HTM::DomainError] when a line has another form
        def triples(file)
          rows = Source.lines(file).reject(&:empty?).map do |line|
            line.match(LINE)&.captures or raise HTM::DomainError, "#{file} has a line that is not Type|relation|Type: #{line[0, 80]}"
          end
          rows.reject { it.last.empty? }
        end

        # @param relation [String]
        # @param rows [Array<Array(String, String, String)>] its triples
        # @return [PredicateDef]
        def predicate(relation, rows)
          pairs      = rows.group_by(&:last).transform_values { |same| same.map { Slug.term(it.first) } }
          signatures = pairs.map { |object, subjects| Signature.new(subject: subjects, object: [Slug.term(object)]) }
          PredicateDef.new(name: Slug.term(relation), same_as: ["umls:#{relation}"], signatures:)
        end
      end
    end
  end
end
