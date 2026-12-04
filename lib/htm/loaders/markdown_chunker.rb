# frozen_string_literal: true

class HTM
  module Loaders
    # Markdown-aware text chunker
    #
    # Splits text into chunks of at most chunk_size characters, cutting at the
    # coarsest markdown boundary that makes the pieces fit: headers, closing
    # code fences, horizontal rules, blank lines, then sentence ends. Lines,
    # words and finally raw characters are used only for a single sentence
    # longer than chunk_size, so chunks start and end on sentences whenever
    # possible. Chunk overlap carries whole trailing pieces (sentences,
    # paragraphs) into the next chunk, never partial ones.
    #
    # @example Basic usage
    #   chunker = MarkdownChunker.new
    #   chunks = chunker.chunk("# Header\n\nParagraph text.\n\n## Subheader\n\nMore text.")
    #
    # @example With custom chunk size
    #   chunker = MarkdownChunker.new(chunk_size: 512, chunk_overlap: 50)
    #   chunks = chunker.chunk(long_text)
    #
    # @example With cursor positions
    #   chunker = MarkdownChunker.new
    #   chunks = chunker.chunk_with_metadata(text)
    #   # => [{ text: "...", cursor: 0 }, { text: "...", cursor: 156 }]
    #
    class MarkdownChunker
      # End of a sentence: terminal punctuation, optional closing quotes,
      # brackets or emphasis, whitespace, then a capitalized word or a
      # lowercase list/figure-panel label such as "b," or "c)"
      SENTENCE_END = /[.!?]["'”’)\]*_]*\s+(?=["'“‘(\[*_]*(?:\p{Lu}|\p{Ll}[,)]\s))/

      HEADING = /\A\#{1,6} /

      # Places to cut, coarsest first; each cut falls at the end of a match
      BOUNDARIES = [
        *(1..6).map { |depth| /\n(?=#{'#' * depth} )/ }, # headers h1..h6
        /(?:```|~~~)\n\n/,                                # closing code fence
        /\n\n(?:\*\*\*|---|___)\n\n/,                     # horizontal rule
        /\n[ \t]*\n/,                                     # blank line
        SENTENCE_END,
        /\n/,
        /[ \t]+/
      ].freeze

      # @param chunk_size [Integer] Maximum characters per chunk (default: from config or 1024)
      # @param chunk_overlap [Integer] Character overlap between chunks (default: from config or 64)
      def initialize(chunk_size: nil, chunk_overlap: nil)
        @chunk_size, @chunk_overlap = self.class.settings(chunk_size:, chunk_overlap:).values_at(:chunk_size, :chunk_overlap)
        return if @chunk_overlap < @chunk_size

        raise ArgumentError, "chunk_overlap (#{@chunk_overlap}) must be less than chunk_size (#{@chunk_size})"
      end

      # Chunk sizes to use: the given ones, falling back to HTM.configuration
      # for any left nil
      #
      # @return [Hash] :chunk_size and :chunk_overlap
      #
      def self.settings(**given)
        config = HTM.configuration
        { chunk_size: config.chunk_size, chunk_overlap: config.chunk_overlap }.merge(given.compact)
      end

      # Prepare text for splitting
      #
      # @param text [String, nil]
      # @return [String, nil] text with normalized line endings, or nil when blank
      #
      def self.normalize(text)
        return if text.nil? || text.strip.empty?

        text.gsub(/\r\n?/, "\n")
      end

      # Split text into markdown-aware chunks (text only)
      #
      # @param text [String] Text to chunk
      # @return [Array<String>] Array of text chunks
      #
      def chunk(text)
        chunk_with_metadata(text).map { it[:text] }
      end

      # Split text into chunks with their positions
      #
      # @param text [String] Text to chunk
      # @return [Array<Hash>] :text (stripped chunk) and :cursor (character
      #   offset of the chunk's first character in the line-ending-normalized text)
      #
      def chunk_with_metadata(text)
        normalized = self.class.normalize(text) or return []

        Splitter.new(normalized, @chunk_size, @chunk_overlap).chunks
      end

      attr_reader :chunk_size, :chunk_overlap

      # Splits one normalized text into chunks
      class Splitter
        # @param text [String] normalized text
        # @param chunk_size [Integer]
        # @param chunk_overlap [Integer]
        def initialize(text, chunk_size, chunk_overlap)
          @text = text
          @chunk_size = chunk_size
          @chunk_overlap = chunk_overlap
        end

        # @return [Array<Hash>] :text and :cursor for each non-blank chunk
        def chunks
          ranges = split(0...@text.length)
          Coalescer.new(@text, @chunk_size).call(ranges).filter_map { chunk_at(it) }
        end

        private

        # Ranges of text, each at most chunk_size long, cut at the coarsest
        # boundary (from level on) that occurs in range
        def split(range, level = 0)
          return [range] unless oversized?(range)
          return hard_split(range) if level == BOUNDARIES.size

          deeper = level + 1
          pieces = pieces(range, BOUNDARIES[level])
          return split(range, deeper) if pieces.one?

          # Oversized pieces are split further on their own; runs of pieces
          # that fit are packed into chunks
          pieces.slice_when { |before, after| oversized?(before) || oversized?(after) }.flat_map do |group|
            first = group.first
            oversized?(first) ? split(first, deeper) : Packer.new(group, @chunk_size, @chunk_overlap).chunks
          end
        end

        # Contiguous ranges covering range, cut at the end of each boundary match
        def pieces(range, boundary)
          start = range.begin
          cuts = matches(range, boundary).map { start + it.end(0) }
          consecutive([start, *cuts, range.end])
        end

        def matches(range, boundary) = @text[range].to_enum(:scan, boundary).map { Regexp.last_match }

        def consecutive(points) = points.uniq.each_cons(2).map { |from, to| from...to }

        def oversized?(range) = range.size > @chunk_size

        # Fixed-size cuts, for a run of text with no whitespace to cut at
        def hard_split(range)
          range.step(@chunk_size).map { |from| from...[from + @chunk_size, range.end].min }
        end

        def chunk_at(range)
          content = @text[range].strip
          { text: content, cursor: cursor_at(range) } unless content.empty?
        end

        # Offset of the first non-blank character in range
        def cursor_at(range) = @text.index(/\S/, range.begin)
      end

      # Packs adjacent pieces (each at most chunk_size) into chunks of at most
      # chunk_size, starting each chunk with the previous one's trailing
      # pieces that fit in chunk_overlap
      class Packer
        # @param pieces [Array<Range>] contiguous ranges
        # @param chunk_size [Integer]
        # @param chunk_overlap [Integer]
        def initialize(pieces, chunk_size, chunk_overlap)
          @pieces = pieces
          @chunk_size = chunk_size
          @chunk_overlap = chunk_overlap
        end

        # @return [Array<Range>]
        def chunks
          chunks = []
          first = 0
          @pieces.each_index do |index|
            next if fits?(first, index)

            chunks << span(first, index - 1)
            first = overlap_start(first, index)
          end
          chunks << span(first, @pieces.size - 1)
        end

        private

        def fits?(first, last) = @pieces[last].end - @pieces[first].begin <= @chunk_size

        def span(first, last) = @pieces[first].begin...@pieces[last].end

        # Index of the earliest piece after first that can open the chunk
        # ending with piece index (that piece itself always can)
        def overlap_start(first, index)
          start = @pieces[index].begin
          ((first + 1)..index).find do |candidate|
            start - @pieces[candidate].begin <= @chunk_overlap && fits?(candidate, index)
          end
        end
      end

      # Joins adjacent chunks that fit together, such as a heading split from
      # the long section it introduces. Works back to front so a heading joins
      # the text after it; text never joins a following chunk that opens a
      # new section.
      class Coalescer
        BODY_LINE = /^(?!\#{1,6} )[ \t]*\S/

        # @param text [String] the text the chunks index into
        # @param chunk_size [Integer]
        def initialize(text, chunk_size)
          @text = text
          @chunk_size = chunk_size
          @joined = []
        end

        # @param chunks [Array<Range>] chunk ranges in text order
        # @return [Array<Range>]
        def call(chunks)
          chunks.reverse_each { add(it) }
          @joined
        end

        private

        def add(chunk)
          following = @joined.first
          if following && joinable?(chunk, following)
            @joined[0] = chunk.begin...following.end
          else
            @joined.unshift(chunk)
          end
        end

        def joinable?(chunk, following)
          chunk.end <= following.begin && following.end - chunk.begin <= @chunk_size &&
            !(heading_at?(following) && body?(chunk))
        end

        def heading_at?(range) = @text[range].lstrip.match?(HEADING)

        def body?(range) = @text[range].match?(BODY_LINE)
      end
    end
  end
end
