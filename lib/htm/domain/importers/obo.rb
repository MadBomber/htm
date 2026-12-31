# frozen_string_literal: true

require_relative '../hierarchy'

class HTM
  module Domain
    module Importers
      # OBO files: the Gene Ontology, the Relation Ontology and most of the OBO
      # Foundry. Obsolete terms are skipped.
      module Obo
        extend Importer

        # synonym: "text" SCOPE [sources]
        SYNONYM = /\A"((?:\\.|[^"\\])*)"\s+([A-Z]+)/
        # Synonym scopes that name the same thing; a BROAD or NARROW one names another
        SAME_THING = %w[EXACT].freeze
        # Scopes that help to find a term in a text
        RELATED = %w[EXACT NARROW RELATED].freeze

        # One [Term] or [Typedef]: its kind, and its tags with their values
        Stanza = Data.define(:kind, :tags) do
          # @param tag [String]
          # @return [String, nil] the tag's first value, without a trailing comment
          def [](tag) = tags[tag]&.first&.sub(/\s+!\s.*\z/, '')

          # @return [String, nil]
          def id = self['id']

          # @return [String, nil]
          def name = self['name']

          # @return [Boolean] whether it is a term, not a relation
          def term? = kind == 'Term'

          # @return [Array<String>] ids of the terms directly above
          def parents = tags.fetch('is_a', []).filter_map { it[/\A\S+/] }

          # @return [Boolean] whether it is in use and has an id and a name
          def usable? = self['is_obsolete'] != 'true' && [id, name].all?

          # @param scopes [Array<String>]
          # @return [Array<String>] the synonyms with one of the scopes
          def synonyms(scopes)
            tags.fetch('synonym', []).filter_map do |value|
              text, scope = value.match(SYNONYM)&.captures
              text.gsub(/\\(.)/, '\1') if scopes.include?(scope)
            end.uniq - [name]
          end
        end

        module_function

        # @param file [String, Pathname]
        # @return [Enumerator::Lazy<Term>] the live terms, placed by is_a
        def vocabulary(file)
          terms     = stanzas(file).select(&:term?).to_h { [it.id, it] }
          hierarchy = Hierarchy.new(terms.transform_values(&:name), terms.transform_values(&:parents))
          terms.lazy.map do |id, term|
            Term.new(external_id: id, label: term.name, synonyms: term.synonyms(RELATED), positions: hierarchy.positions(id))
          end
        end

        # @param file [String, Pathname]
        # @param type [String] the entity type of its records
        # @param namespace [String, nil] only the terms of this namespace ("biological_process")
        # @return [Enumerator::Lazy<AuthorityRecord>] the live terms with their exact synonyms
        def authority(file, type:, namespace: nil)
          stanzas(file).lazy.select { it.term? && [nil, it['namespace']].include?(namespace) }.map do |term|
            AuthorityRecord.new(external_id: term.id, name: term.name, synonyms: term.synonyms(SAME_THING), entity_type: type)
          end
        end

        # @param file [String, Pathname]
        # @return [Array<TypeDef, PredicateDef>] the relations, and the terms
        #   they name as domain or range (a term defined in another file by its id)
        def profile(file)
          terms, relations = stanzas(file).partition(&:term?)
          names = terms.to_h { [it.id, it.name] }
          ends  = relations.flat_map { [it['domain'], it['range']] }.compact.uniq
          ends.map { TypeDef.new(name: Slug.term(names.fetch(it, it)), same_as: [it]) }.uniq(&:name) +
            relations.map { predicate(it, names) }
        end

        # @param relation [Stanza] a Typedef
        # @param names [Hash{String => String}] term id => name
        # @return [PredicateDef]
        def predicate(relation, names)
          subject, object = [relation['domain'], relation['range']].map { |id| id ? [Slug.term(names.fetch(id, id))] : [] }
          PredicateDef.new(name: Slug.term(relation.name), description: quoted(relation['def']),
                           same_as: [relation.id], signatures: [Signature.new(subject:, object:)])
        end

        # @param text [String, nil] "\"A definition.\" [source]"
        # @return [String, nil] A definition.
        def quoted(text) = text&.slice(/\A"((?:\\.|[^"\\])*)"/, 1)&.gsub(/\\(.)/, '\1')

        # @param file [String, Pathname]
        # @return [Array<Stanza>] the usable ones
        # @raise [HTM::DomainError] when the file has no stanzas at all
        def stanzas(file)
          all = enum_for(:each_stanza, file).to_a
          raise HTM::DomainError, "#{file} is not an OBO file: it has no [Term] or [Typedef]" if all.empty?

          all.select(&:usable?)
        end

        # @param file [String, Pathname]
        # @yieldparam stanza [Stanza]
        # @return [void]
        def each_stanza(file)
          stanza = nil
          Source.each_line(file) do |line|
            if (kind = line[/\A\[(\w+)\]\s*\z/, 1])
              yield stanza if stanza
              stanza = Stanza.new(kind:, tags: {})
            elsif stanza
              tag, value = line.split(': ', 2)
              (stanza.tags[tag] ||= []) << value if value
            end
          end
          yield stanza if stanza
        end
      end
    end
  end
end
