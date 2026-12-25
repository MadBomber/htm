# frozen_string_literal: true

require 'cgi/escape'

class HTM
  module Domain
    module Importers
      # Medical Subject Headings: the descriptor file (descYYYY.xml or .gz) of
      # the US National Library of Medicine
      #
      # The file is about 300 MB of XML and is read one DescriptorRecord at a
      # time. It is scanned for the few elements needed and never given to an
      # XML parser: no DTD is fetched and no entity is expanded beyond the
      # five that XML predefines and character references. A file that
      # declares entities of its own is refused.
      module Mesh
        extend Importer

        RECORD_END = '</DescriptorRecord>'
        # A real record is under 1 MB; a longer one is not a MeSH file
        MAX_RECORD = 16 * 1024 * 1024

        # The 16 categories, which the file names only by their letter
        CATEGORIES = {
          'A' => 'Anatomy', 'B' => 'Organisms', 'C' => 'Diseases', 'D' => 'Chemicals and Drugs',
          'E' => 'Analytical, Diagnostic and Therapeutic Techniques, and Equipment', 'F' => 'Psychiatry and Psychology',
          'G' => 'Phenomena and Processes', 'H' => 'Disciplines and Occupations',
          'I' => 'Anthropology, Education, Sociology, and Social Phenomena', 'J' => 'Technology, Industry, and Agriculture',
          'K' => 'Humanities', 'L' => 'Information Science', 'M' => 'Named Groups', 'N' => 'Health Care',
          'V' => 'Publication Characteristics', 'Z' => 'Geographicals'
        }.freeze

        # Tree position => entity type; the longest one a descriptor is under
        # counts. Descriptors under none of them are not entities.
        ENTITY_TYPES = {
          'A' => 'anatomy', 'A11' => 'cell_type', 'A11.251.210' => 'cell_line', 'B' => 'species', 'C' => 'disease',
          'D' => 'chemical', 'F03' => 'disease'
        }.freeze

        # The parts of a descriptor HTM uses. trees are its tree numbers, the
        # shortest first.
        Descriptor = Data.define(:id, :label, :synonyms, :trees) do
          # @return [Hash{String => String}] its tree numbers, each with its label
          def places = trees.to_h { [it, label] }

          # @param labels [Hash{String => String}] tree number => label, of every descriptor and category
          # @return [Term] with a position per tree number; a descriptor without one is a top term
          def term(labels)
            positions = trees.map { |tree| Mesh.branch(tree).filter_map { labels[it] } }
            positions << [label] if positions.empty?
            Term.new(external_id: id, label:, synonyms:, positions:)
          end
        end

        module_function

        # @param file [String, Pathname]
        # @return [Enumerator::Lazy<Term>] a term per descriptor, with a position per tree number
        # @raise [HTM::DomainError] when the file is not a MeSH descriptor file
        def vocabulary(file)
          found  = descriptors(file).to_a
          labels = found.reduce(CATEGORIES.dup) { |all, descriptor| all.update(descriptor.places) }
          found.lazy.map { it.term(labels) }
        end

        # @param file [String, Pathname]
        # @param types [Hash{String => String}] tree position => entity type
        # @return [Enumerator::Lazy<AuthorityRecord>] a record per descriptor under one of the positions
        # @raise [HTM::DomainError] when the file is not a MeSH descriptor file
        def authority(file, types: ENTITY_TYPES)
          descriptors(file).lazy.filter_map do |descriptor|
            entity_type = entity_type(descriptor.trees, types) or next
            AuthorityRecord.new(external_id: "MESH:#{descriptor.id}", name: descriptor.label, synonyms: descriptor.synonyms,
                                entity_type:)
          end
        end

        # @param trees [Array<String>] a descriptor's tree numbers
        # @param types [Hash{String => String}]
        # @return [String, nil] the type of the longest of the positions that a tree number is under
        def entity_type(trees, types)
          position = trees.flat_map { branch(it) }.select { types.key?(it) }.max_by(&:length)
          types[position]
        end

        # @param tree [String] "C10.597.606"
        # @return [Array<String>] its category letter and every level above it: ["C", "C10", "C10.597", "C10.597.606"]
        def branch(tree)
          levels = tree.split('.')
          [tree[0], *(1..levels.size).map { levels.first(it).join('.') }]
        end

        # @param file [String, Pathname]
        # @return [Enumerator<Descriptor>] in file order
        # @raise [HTM::DomainError] when the file is not a MeSH descriptor file
        def descriptors(file) = enum_for(:each_descriptor, file)

        # @param file [String, Pathname]
        # @yieldparam descriptor [Descriptor]
        # @return [void]
        # @raise [HTM::DomainError] when the file is not a MeSH descriptor file
        def each_descriptor(file)
          count = 0
          Source.stream(file) do |io|
            while (text = io.gets(RECORD_END, MAX_RECORD))
              descriptor = descriptor(checked(text, file)) or next
              count += 1
              yield descriptor
            end
          end
          raise HTM::DomainError, "#{file} has no MeSH descriptor records" if count.zero?
        end

        # @param text [String] a part of the file, up to the end of a record
        # @return [String] +text+
        # @raise [HTM::DomainError] when it declares entities, or a record never ends
        def checked(text, file)
          text = text.scrub
          raise HTM::DomainError, "#{file} declares XML entities; MeSH files do not" if text.include?('<!ENTITY')
          return text if text.end_with?(RECORD_END) || text.bytesize < MAX_RECORD

          raise HTM::DomainError, "#{file} has a record longer than #{MAX_RECORD} bytes; it is not a MeSH descriptor file"
        end

        # @param xml [String] the text of one DescriptorRecord
        # @return [Descriptor, nil] nil for text without one, such as the end of the file
        def descriptor(xml)
          id    = xml[%r{<DescriptorUI>([^<]+)</DescriptorUI>}, 1] or return
          label = text(xml[%r{<DescriptorName>\s*<String>([^<]+)</String>}, 1].to_s)
          trees = xml.scan(%r{<TreeNumber>([^<]+)</TreeNumber>}).flatten
          terms = xml.scan(%r{</TermUI>\s*<String>([^<]+)</String>}).flatten.map { text(it) }
          Descriptor.new(id:, label:, synonyms: terms.uniq - [label], trees: trees.sort_by { [it.count('.'), it] })
        end

        # @param xml [String] character data
        # @return [String] with the predefined entities and character references replaced
        def text(xml) = CGI.unescapeHTML(xml).strip
      end
    end
  end
end
