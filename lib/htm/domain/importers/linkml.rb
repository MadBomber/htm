# frozen_string_literal: true

require 'yaml'
require 'date'

class HTM
  module Domain
    module Importers
      # LinkML schemas: the Biolink Model
      #
      # Classes become entity types and slots become predicates. A slot's
      # domain or range is often an abstract mixin ("chemical or drug or
      # treatment"); it is replaced by the topmost real classes that carry the
      # mixin. A slot without a domain or range takes its parent's.
      module Linkml
        extend Importer

        # A schema: its classes and slots by name, and what they inherit
        class Schema
          # @param data [Hash] the parsed file
          # @param type_root [String] entity types are the classes below this one
          # @param predicate_root [String] predicates are the slots below this one
          def initialize(data, type_root:, predicate_root:)
            @classes, @slots = data.values_at('classes', 'slots').map { |all| all.to_h.transform_values(&:to_h) }
            @type_root       = type_root
            @predicate_root  = predicate_root
          end

          # @return [Hash{String => Hash}] the classes below the type root (every class that is
          #   not a mixin or abstract, in a schema without that root)
          def types
            @types ||= if @classes.key?(@type_root) then below(@classes, @type_root)
                       else @classes.reject { |_, definition| definition.values_at('mixin', 'abstract').any? }
                       end
          end

          # @return [Hash{String => Hash}] the slots below the predicate root (those whose
          #   range is a class, in a schema without that root)
          def predicates
            @predicates ||= if @slots.key?(@predicate_root) then below(@slots, @predicate_root)
                            else @slots.select { |_, definition| @classes.key?(definition['range']) }
                            end
          end

          # The entity types a slot accepts at one end
          #
          # @param slot [String]
          # @param side [String] domain or range
          # @return [Array<String>] [] when neither the slot nor one it inherits from says
          def accepted(slot, side)
            above = lineage(@slots, slot) - [@predicate_root]
            named = above.lazy.filter_map { @slots.dig(it, side) }.first
            return [] unless named

            types.key?(named) ? [named] : carriers(named)
          end

          private

          # @return [Array<String>] the topmost entity types that carry a mixin
          def carriers(mixin)
            carrying = types.keys.select { mixins(it).include?(mixin) }
            carrying.reject { |name| (lineage(@classes, name) - [name]).intersect?(carrying) }
          end

          # @return [Array<String>] every mixin of a class, its own and the inherited ones
          def mixins(name)
            (@mixins ||= {})[name] ||= lineage(@classes, name).flat_map do |ancestor|
              own = Array(@classes.dig(ancestor, 'mixins'))
              own.flat_map { [it, *(lineage(@classes, it) - [it])] }
            end.uniq
          end

          def below(all, root) = all.select { |name, _| name != root && lineage(all, name).include?(root) }

          # @return [Array<String>] a name and its is_a ancestors; stops at a cycle
          def lineage(all, name)
            line = []
            while name && !line.include?(name)
              line << name
              name = all.dig(name, 'is_a')
            end
            line
          end
        end

        module_function

        # @param file [String, Pathname]
        # @param prefix [String] put before a name in same_as
        # @param type_root [String] the class whose descendants are the entity types
        # @param predicate_root [String] the slot whose descendants are the predicates
        # @return [Array<TypeDef, PredicateDef>]
        # @raise [HTM::DomainError] when the file is not a LinkML schema
        def profile(file, prefix: 'biolink', type_root: 'named thing', predicate_root: 'related to')
          schema = Schema.new(read(file), type_root:, predicate_root:)
          types  = schema.types.map do |name, definition|
            TypeDef.new(name: Slug.term(name), description: definition['description'], same_as: ["#{prefix}:#{class_name(name)}"])
          end
          types + schema.predicates.map { |name, definition| predicate(schema, name, definition, prefix) }
        end

        # @return [PredicateDef]
        def predicate(schema, name, definition, prefix)
          subject, object = %w[domain range].map { |side| schema.accepted(name, side).map { Slug.term(it) } }
          PredicateDef.new(name: Slug.term(name), description: definition['description'], same_as: ["#{prefix}:#{name.tr(' ', '_')}"],
                           signatures: [Signature.new(subject:, object:)])
        end

        # @param name [String] "gene or gene product"
        # @return [String] as Biolink writes a class in an identifier: "GeneOrGeneProduct"
        def class_name(name) = name.split.map { it[0].upcase + it[1..] }.join

        # @param file [String, Pathname]
        # @return [Hash]
        # @raise [HTM::DomainError]
        def read(file)
          data = Source.stream(file) { YAML.safe_load(it, permitted_classes: [Date, Time], filename: file.to_s) }
          return data if data.is_a?(Hash) && data['classes'].is_a?(Hash)

          raise HTM::DomainError, "#{file} is not a LinkML schema: it has no classes"
        rescue Psych::Exception => e
          raise HTM::DomainError, "Cannot read #{file}: #{e.message}"
        end
      end
    end
  end
end
