# frozen_string_literal: true

class HTM
  module Domain
    # The tag vocabulary a profile names, with the profile's own limits on it
    #
    # name      - the name it was imported under ("mesh")
    # max_depth - the deepest level offered as a tag; nil for no limit
    # stop      - terms never offered, by label or identifier ("Humans",
    #             "D006801"): headings so general that they group nothing
    TagSource = Data.define(:name, :max_depth, :stop) do
      # @param value [String, Hash, nil] a profile's tag_vocabulary
      # @return [TagSource, nil]
      def self.from(value)
        case value
        in nil then nil
        in String then new(name: value)
        in Hash then new(**value.transform_keys(&:to_sym))
        end
      end

      def initialize(name:, max_depth: nil, stop: nil) = super(name:, max_depth:, stop: Array(stop))
    end

    # Marks an Array of tag names as the vocabulary terms a text may be about,
    # given to a tag extractor in place of a sample of existing tags. A custom
    # extractor sees an Array of String; the default one words its prompt by it.
    module TermNames; end
  end
end
