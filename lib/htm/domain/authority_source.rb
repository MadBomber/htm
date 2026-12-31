# frozen_string_literal: true

require_relative 'named_source'

class HTM
  module Domain
    # An entity authority a profile names. It is consulted for the entity
    # types that profile defines, and no others.
    #
    # name           - the name it was imported under ("hgnc")
    # case_sensitive - whether a name must be written as published. True unless
    #                  the profile says otherwise: CAT is a gene, a cat is not.
    AuthoritySource = Data.define(:name, :case_sensitive) do
      extend NamedSource

      def initialize(name:, case_sensitive: nil) = super(name:, case_sensitive: case_sensitive != false)

      # @param text [String]
      # @return [Array(Symbol, String)] the authority_records column its names are compared in, and the text as compared
      def key(text) = case_sensitive ? [:names, text] : [:folded, Slug.fold(text)]
    end
  end
end
