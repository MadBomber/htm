# frozen_string_literal: true

class HTM
  module Domain
    # Reads what a profile names from outside itself: a name alone, or a
    # mapping of the name with settings. Extends the Data class it makes.
    module NamedSource
      # @param value [String, Hash, nil]
      # @return [Data, nil]
      def from(value)
        case value
        in nil then nil
        in String then new(name: value)
        in Hash then new(**value.transform_keys(&:to_sym))
        end
      end
    end
  end
end
