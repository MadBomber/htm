# frozen_string_literal: true

class HTM
  module Domain
    # What a profile makes of one frontmatter key
    #
    # key         - the frontmatter key ("mesh_major")
    # tags        - the vocabulary its values are headings of, or nil
    # entities    - the entity type its values are names of, or nil
    # every_chunk - whether a heading tags every chunk of the file, and not
    #               only those that name it
    FrontmatterRule = Data.define(:key, :tags, :entities, :every_chunk) do
      # @param mapping [Hash{String => Hash}, nil] a profile's frontmatter
      # @return [Array<FrontmatterRule>]
      def self.all(mapping) = mapping.to_h.map { |key, rule| new(key:, **rule.transform_keys(&:to_sym)) }

      def initialize(key:, tags: nil, entities: nil, every_chunk: nil) = super(key:, tags:, entities:, every_chunk: every_chunk == true)

      # @param frontmatter [Hash, nil]
      # @return [Array<String>] the key's values, a single one as a list
      def values(frontmatter) = Array(frontmatter.to_h[key]).grep(String)
    end
  end
end
