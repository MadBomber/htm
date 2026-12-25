# frozen_string_literal: true

class HTM
  module Bench
    # Which chunks of a loaded paper are in its methods section
    #
    # Laboratory method ("Samples were rinsed twice in cold PBS") names
    # reagents, not findings, so its figures are reported apart.
    module Sections
      HEADING = /^(\#{1,6})\s+(.+?)\s*$/
      METHODS = /\b(?:methods?|materials|experimental procedures)\b/i

      # @param contents [Array<String>] a file's chunks, in order
      # @return [Array<Boolean>] whether each chunk is, or ends, in the methods section
      def self.methods(contents)
        level = nil
        contents.map do |content|
          content.scan(HEADING) { |marks, title| level = within(level, marks.size, title) }
          !level.nil?
        end
      end

      # @param level [Integer, nil] of the methods heading the text is under; nil elsewhere
      # @param depth [Integer] of the next heading
      # @param title [String] the next heading
      # @return [Integer, nil] the level after that heading: one below a methods heading is still under it
      def self.within(level, depth, title)
        return level if level && depth > level

        depth if title.match?(METHODS)
      end
    end
  end
end
