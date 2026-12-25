# frozen_string_literal: true

class HTM
  module Domain
    # The annotation service a profile names (see HTM::Annotators)
    #
    # name  - what it is registered as ("pubtator")
    # types - the service's own types => entity types of the profile; what is
    #         left out keeps the service's usual mapping
    AnnotatorSource = Data.define(:name, :types) do
      # @param value [String, Hash, nil] a profile's annotator
      # @return [AnnotatorSource, nil]
      def self.from(value)
        case value
        in nil then nil
        in String then new(name: value)
        in Hash then new(**value.transform_keys(&:to_sym))
        end
      end

      def initialize(name:, types: nil) = super(name:, types: types.to_h)
    end
  end
end
