# frozen_string_literal: true

class HTM
  # Entity Text - the string work behind entities: how names and types are
  # normalized, and where a name appears in a text. Pure functions; no
  # database, no LLM.
  #
  # @example
  #   HTM::EntityText.normalize_name("  Alice \n Chen ")     # => "Alice Chen"
  #   HTM::EntityText.normalize_type("Work of Art")          # => "work_of_art"
  #   HTM::EntityText.locate("Dr. Chen moved.", "dr. chen")  # => { start_offset: 0, end_offset: 8 }
  #   HTM::EntityText.generic_reference?("the company")       # => true
  #
  module EntityText
    # What .locate returns when the text is not found
    NOWHERE = { start_offset: nil, end_offset: nil }.freeze

    # Words that stand in for a name without being one
    PRONOUNS = %w[
      i me my mine myself we us our ours ourselves you your yours yourself yourselves
      he him his himself she her hers herself it its itself they them their theirs themselves
      this that these those who whom whose someone somebody anyone anybody everyone everybody
    ].freeze

    # Words that may come before a generic noun ("the company", "our team")
    DETERMINERS = %w[the a an this that these those my our your his her its their].freeze

    # Nouns that name a kind of entity, not one entity
    GENERIC_NOUNS = %w[
      person people man woman guy user customer client company organization organisation business firm
      team group department place city country location product project service system tool app event meeting
    ].freeze

    # Scripts written without spaces between words: a name in one of them
    # is not set off from the words around it
    SPACELESS = '\p{Han}\p{Hiragana}\p{Katakana}\p{Thai}\p{Lao}\p{Khmer}\p{Myanmar}'

    class << self
      # Characters written for a hyphen: hyphen, non-breaking hyphen, figure
      # dash, en dash, minus sign, small and fullwidth hyphen-minus. A name
      # stores each as "-", and "-" in a name matches any of them in a text,
      # so "scRNA-seq" and "scRNA" + U+2011 + "seq" are one name.
      #
      # @return [String]
      def dashes = "\u2010\u2011\u2012\u2013\u2212\uFE63\uFF0D"

      # A name as entities store and compare it: Unicode NFC, every hyphen
      # written as "-" (see .dashes), runs of whitespace collapsed to one
      # space, no leading or trailing space
      #
      # @param name [#to_s]
      # @return [String]
      #
      def normalize_name(name) = name.to_s.unicode_normalize(:nfc).tr(dashes, '-').gsub(/[[:space:]]+/, ' ').strip

      # A type as entities store it: lowercase, words joined by "_"
      #
      # @param type [#to_s] e.g. :person, "Work of Art"
      # @return [String] e.g. "person", "work_of_art"
      #
      def normalize_type(type) = type.to_s.strip.downcase.gsub(/[\s-]+/, '_')

      # Is the text a pronoun or a bare generic reference ("she", "they",
      # "the company", "our team", "team") instead of a name? Such a text
      # says nothing about which entity is meant, and as an alias it would
      # match almost any query. Case and the punctuation around it are
      # ignored; any further word makes it a name ("The Team Company").
      #
      # @param text [#to_s]
      # @return [Boolean]
      #
      def generic_reference?(text)
        words = normalize_name(text).downcase.scan(/[\p{L}\p{N}]+/)
        case words
        in [word] then PRONOUNS.include?(word) || DETERMINERS.include?(word) || GENERIC_NOUNS.include?(word)
        in [determiner, noun] then DETERMINERS.include?(determiner) && GENERIC_NOUNS.include?(noun)
        else false
        end
      end

      # Where a surface text first appears in a content: as a whole word,
      # whatever the case, the Unicode normalization form and the spacing
      # of its words (see .surface_pattern)
      #
      # @param content [String, nil]
      # @param text [String]
      # @return [Hash] { start_offset:, end_offset: } in characters of the
      #   content as given, end exclusive; both nil when the text is not found
      #
      def locate(content, text) = occurrence(content, text)&.slice(:start_offset, :end_offset) || NOWHERE

      # The first whole-word occurrence of a surface text in a content.
      # Both are compared composed (NFC), so "é" matches "e" followed by a
      # combining accent; the offsets are those of the content as given.
      #
      # @param content [String, nil]
      # @param text [String]
      # @return [Hash, nil] { surface_text:, start_offset:, end_offset: } with
      #   the text as the content writes it (normalized); nil when it is not there
      #
      def occurrence(content, text)
        return nil if normalize_name(text).empty?

        original = content.to_s
        composed = original.unicode_normalize(:nfc)
        match = composed.match(surface_pattern(text)) or return nil

        start, finish = match.offset(0)
        start, finish = original_span(original, start, finish) unless composed == original
        { surface_text: normalize_name(match[0]), start_offset: start, end_offset: finish }
      end

      # A pattern matching a surface text as whole words: case is ignored,
      # any Unicode whitespace (a no-break space too) separates its words,
      # a hyphen matches any character written for one (.dashes),
      # and it may not sit inside a longer word or number. An end of the
      # text in a script written without spaces (SPACELESS) needs no such
      # boundary, and a neighbour in such a script is none: "田中" is found
      # in "田中さんは東京に行った".
      #
      # @param text [String]
      # @return [Regexp] for a composed (NFC) content
      #
      def surface_pattern(text)
        name  = normalize_name(text)
        words = name.split.map { Regexp.escape(it).gsub('\-', "[-#{dashes}]") }.join('[[:space:]]+')
        # A letter or digit of a script that does separate its words
        touching = "[\\p{L}\\p{N}&&[^#{SPACELESS}]]"
        before = "(?<!#{touching})" unless spaceless?(name[0])
        after  = "(?!#{touching})" unless spaceless?(name[-1])
        /#{before}#{words}#{after}/i
      end

      # Is the character of a script written without spaces between words?
      #
      # @param character [String, nil]
      # @return [Boolean]
      #
      def spaceless?(character) = character.to_s.match?(/\A[#{SPACELESS}]/o)

      # The characters of a content that its composed (NFC) characters
      # start...finish were made from. Composition never crosses a grapheme
      # cluster, so each cluster is composed on its own and counted.
      #
      # @param original [String] the content as given
      # @param start [Integer] first character, in the composed content
      # @param finish [Integer] end (exclusive), in the composed content
      # @return [Array(Integer, Integer)] start and end (exclusive) in +original+
      #
      def original_span(original, start, finish)
        spans = cluster_spans(original)
        [spans.dig(start, 0), spans.dig(finish - 1, 1)]
      end

      # For each character of the composed (NFC) form of a text, where the
      # grapheme cluster it came from starts and ends in the text
      #
      # @param text [String]
      # @return [Array<Array(Integer, Integer)>] one [start, end (exclusive)] per composed character
      #
      def cluster_spans(text)
        position = 0
        text.each_grapheme_cluster.flat_map do |cluster|
          span = [position, position += cluster.length]
          [span] * cluster.unicode_normalize(:nfc).length
        end
      end

      # The first place any of the names appears in a text as a whole word,
      # whatever the case; longer names are tried first, so "Alice Chen" wins
      # over "Chen"
      #
      # @param text [String, nil]
      # @param names [Array<String>]
      # @return [Hash, nil] { surface_text:, start_offset:, end_offset: } with
      #   the name as the text writes it (normalized); nil when none appears
      #
      def find_name(text, names)
        names.sort_by { -it.to_s.length }.each do |name|
          found = occurrence(text, name) and return found
        end
        nil
      end
    end
  end
end
