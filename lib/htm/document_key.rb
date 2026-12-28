# frozen_string_literal: true

class HTM
  # The metadata key that tells documents apart which are stored as several
  # nodes: distinct: of HTM#recall, HTM#count and HTM#facets, as
  # HTM::SearchFilters keeps it. Nodes with the same value are one document.
  #
  # A value is compared as a whole and with its JSON type: 5 and "5" are two
  # documents, and so are two different lists. A node without the key, or with
  # null for it, belongs to no document. The namespace is not part of it: when
  # several are read, one value in two of them is one document, so the key has
  # to be unique across the namespaces read.
  #
  # @!attribute name [String] a top-level key of nodes.metadata
  DocumentKey = Data.define(:name) do
    # @param name [String, Symbol, nil]
    # @return [DocumentKey, nil] nil for nil
    def self.build(name) = name && new(name: name.to_s)

    # @param table_alias [String, nil] alias of the nodes table
    # @return [String] SQL expression: the node's value, as jsonb
    def value_sql(table_alias = nil) = "(#{[table_alias, 'metadata'].compact.join('.')} -> #{HTM.db.literal(name)})"

    # What nodes are grouped by. As text in byte order values sort several
    # times faster than as jsonb.
    #
    # @param table_alias [String, nil]
    # @return [String] SQL expression
    def text_sql(table_alias = nil) = "#{value_sql(table_alias)}::text COLLATE \"C\""

    # @param table_alias [String, nil]
    # @return [String] SQL condition: the node belongs to a document
    def held_sql(table_alias = nil) = "#{value_sql(table_alias)} <> 'null'::jsonb"
  end
end
