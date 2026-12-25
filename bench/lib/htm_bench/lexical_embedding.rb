# frozen_string_literal: true

require "zlib"

class HTM
  module Bench
    # A deterministic embedding that needs no model: each word of the text is
    # hashed (CRC32) into one of a fixed number of dimensions, with a sign
    # from a second hash, and the vector is scaled to length 1. The same text
    # gives the same vector in every process and on every machine.
    #
    # It is NOT a semantic embedding. Two texts are close when they share
    # words, and only then: "car" and "automobile" are unrelated. A run that
    # uses it measures HTM's pipeline and the fusion of its sources, not the
    # quality of semantic search.
    module LexicalEmbedding
      NAME = "lexical-hash-crc32"
      DIMENSIONS = 256
      CAVEAT = "Lexical-hash embedding: the vector source measures word overlap, not meaning. " \
               "This run measures the pipeline and the fusion, not semantic quality."

      # Words too common to say what a text is about
      STOPWORDS = %w[
        a an and are as at be been but by did do does for from had has have he her his i in is it its me my of on or
        our she so that the their them then there they this to us was we were what when where which who will with you your
      ].freeze

      # Word endings removed, longest first, when at least three letters are left
      SUFFIXES = %w[ing ies ed es s].freeze

      class << self
        # @param text [String]
        # @param dimensions [Integer]
        # @return [Array<Float>] a vector of length 1 (the first axis for a text with no words)
        def embed(text, dimensions: DIMENSIONS)
          vector = Array.new(dimensions, 0.0)
          terms(text).tally.each { |term, count| vector[bucket(term, dimensions)] += sign(term) * Math.sqrt(count) }
          normalize(vector)
        end

        # @return [Proc] what HTM.configure's embedding_generator takes; like
        #   the default generator it also answers `batch`, for several texts
        def generator(dimensions: DIMENSIONS)
          single = ->(text) { embed(text, dimensions:) }
          single.define_singleton_method(:batch) { |texts| texts.map(&single) }
          single
        end

        # @param text [String]
        # @return [Array<String>] its words, lowercase, stemmed, without stopwords
        def terms(text) = text.to_s.downcase.scan(/[a-z0-9]+/).reject { STOPWORDS.include?(it) }.map { stem(it) }

        # @param word [String] lowercase
        # @return [String] the word without its ending ("studies" and "studied" give "stud")
        def stem(word)
          suffix = SUFFIXES.find { word.end_with?(it) && word.size - it.size >= 3 }
          suffix ? word[0, word.size - suffix.size] : word
        end

        # @param term [String]
        # @param dimensions [Integer]
        # @return [Integer] the term's dimension
        def bucket(term, dimensions) = Zlib.crc32(term) % dimensions

        # @param term [String]
        # @return [Float] 1.0 or -1.0, so two terms sharing a dimension do not always add up
        def sign(term) = Zlib.crc32("#{term}#").even? ? 1.0 : -1.0

        # @param vector [Array<Float>]
        # @return [Array<Float>] the vector scaled to length 1; the first axis for a zero vector
        def normalize(vector)
          length = Math.sqrt(vector.sum { it * it })
          return vector.each_index.map { it.zero? ? 1.0 : 0.0 } if length.zero?

          vector.map { (it / length).round(6) }
        end
      end
    end
  end
end
