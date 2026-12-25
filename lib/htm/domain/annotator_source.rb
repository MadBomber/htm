# frozen_string_literal: true

require_relative 'named_source'

class HTM
  module Domain
    # The annotation service a profile names (see HTM::Annotators)
    #
    # name  - what it is registered as ("pubtator")
    # types - the service's own types => entity types of the profile; what is
    #         left out keeps the service's usual mapping
    AnnotatorSource = Data.define(:name, :types) do
      extend NamedSource

      def initialize(name:, types: nil) = super(name:, types: types.to_h)
    end
  end
end
