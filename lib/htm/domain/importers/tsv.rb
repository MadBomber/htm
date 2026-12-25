# frozen_string_literal: true

class HTM
  module Domain
    module Importers
      # Delimited text with a header line, one record per line: the HGNC gene
      # file and most other authority downloads. The caller says which columns
      # hold what.
      module Tsv
        extend Importer

        # Which columns hold what
        #
        # id             - column of the identifier
        # label          - column of the approved name
        # type           - the entity type of the records
        # synonyms       - columns of other names, as a list or separated by commas
        # separator      - between columns
        # list_separator - between the names in one synonym column
        Layout = Data.define(:id, :label, :type, :synonyms, :separator, :list_separator) do
          def initialize(synonyms: [], separator: "\t", list_separator: '|', **)
            super(synonyms: Array(synonyms).flat_map { it.split(',') }.map(&:strip), separator:, list_separator:, **)
          end

          # @return [Array<String>] the columns read
          def columns = [id, label, *synonyms]

          # @param line [String]
          # @return [Array<String>] its cells
          def cells(line) = line.split(separator, -1).map { Tsv.unquote(it) }

          # @param values [Array<String>] the values of +columns+ in one line
          # @return [AuthorityRecord, nil] nil without an identifier or a name
          def record(values)
            external_id, name, *names = values
            return if [external_id, name].any?(&:empty?)

            others = names.flat_map { it.split(list_separator) }.map(&:strip).reject(&:empty?)
            AuthorityRecord.new(external_id:, name:, synonyms: others.uniq - [name], entity_type: type)
          end
        end

        module_function

        # @param file [String, Pathname]
        # @param layout [Hash] what Layout takes: id:, label: and type:, optionally synonyms:, separator: and list_separator:
        # @return [Enumerator::Lazy<AuthorityRecord>] lines without an identifier or a name are left out
        # @raise [HTM::DomainError] when the header lacks a column
        #
        # @example HGNC
        #   Tsv.authority("hgnc_complete_set.txt", id: "hgnc_id", label: "symbol",
        #                 synonyms: %w[alias_symbol prev_symbol], type: "gene")
        def authority(file, **layout)
          layout = Layout.new(**layout)
          enum_for(:each_row, file, layout).lazy.filter_map { layout.record(it) }
        end

        # @param file [String, Pathname]
        # @param layout [Layout]
        # @yieldparam values [Array<String>] the values of the layout's columns in one line; "" for an empty one
        # @return [void]
        # @raise [HTM::DomainError] when the header lacks a column
        def each_row(file, layout)
          indexes = nil
          Source.each_line(file) do |line|
            cells = layout.cells(line)
            next yield(indexes.map { cells[it].to_s }) if indexes

            indexes = column_indexes(cells, layout.columns, file)
          end
        end

        # @param cell [String]
        # @return [String] without surrounding quotes and spaces
        def unquote(cell)
          cell = cell.strip
          cell.match?(/\A".*"\z/) ? cell[1..-2].gsub('""', '"') : cell
        end

        # @param header [Array<String>]
        # @param columns [Array<String>]
        # @return [Array<Integer>]
        # @raise [HTM::DomainError] naming the columns the header lacks
        def column_indexes(header, columns, file)
          missing = columns - header
          return columns.map { header.index(it) } if missing.empty?

          raise HTM::DomainError, "#{file} has no column #{missing.join(', ')} (its columns: #{header.join(', ')[0, 500]})"
        end
      end
    end
  end
end
