# frozen_string_literal: true

require 'json'

class HTM
  # What another metadata key may hold instead, as one of the values of a key
  #
  # The keys of a metadata: filter must all match. This joins conditions on
  # different keys by "or": given among the values of a key, it matches a
  # memory whose metadata match it, whatever that key holds.
  #
  # It belongs to the key it is given for. What is asked of other keys still
  # has to match as well, and HTM#facets with except: leaves it out together
  # with the other values of its key.
  #
  # @example in the hall, or in no room, which this application stores as { "lacks": ["room"] }
  #   htm.recall("lamp", metadata: { room: ["hall", HTM::MetadataMatch.of(lacks: "room")], kind: "note" })
  #
  # @example written by Chen, or reviewed by Chen in 2026
  #   htm.count("amyloid", metadata: { author: ["Chen", HTM::MetadataMatch.of(reviewer: "Chen", year: 2026)] })
  #
  # @!attribute wanted [Hash] as for metadata:; every key must match
  MetadataMatch = Data.define(:wanted) do
    # @param wanted [Hash] metadata key => value, or an Array of values any of which will do
    # @return [MetadataMatch]
    def self.of(wanted) = new(wanted:)

    # @return [String] as the recall log keeps it
    def to_s = "metadata #{wanted.to_json}"
  end
end
