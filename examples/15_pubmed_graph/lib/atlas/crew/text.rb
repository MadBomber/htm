# frozen_string_literal: true

module Atlas
  module Crew
    # Reading text without a model: its sentences, the words that carry the
    # meaning, its numbers, and which sentence is closest to a claim.
    module Text
      STOPWORDS = %w[a about after all also an and any are as at be been between but by can change changed common did do does for found from had has have
                     how in into is it its many may more most no not number of on one or other people research say says show shown some studied studies
                     study such than that the their them there these they this those to used using was were what when where which who why will
                     with within would article articles memory paper papers patient patients].to_h { [it, true] }.freeze
      # A period after one of these does not end a sentence
      SHORT     = /\b(?:e\.g|i\.e|vs|al|cf|approx|Dr|Fig|No|St|spp?)\.\z/i
      SENTENCE  = /.+?[.!?]["”)*]*(?:\s*\[[^\[\]]+\])*(?=\s+[A-Z0-9“"(*]|\s*\z)|.+\z/m
      NUMBER    = /(?<![\w.])\d+(?:[.,]\d+)*(?!\w)/
      # The numbers of these are names
      NAMED     = /\b(?:trisomy|chromosomes?|hsa|type|phase|grade|covid)[- ]\d+\b/i
      UNITS     = %w[zero one two three four five six seven eight nine ten eleven twelve thirteen fourteen fifteen sixteen seventeen eighteen nineteen].freeze
      TENS      = %w[twenty thirty forty fifty sixty seventy eighty ninety].freeze
      SPELLED   = /\b(?:(#{TENS.join('|')})(?:[- ](#{UNITS[1..9].join('|')}))?|(#{UNITS.join('|')}))\b/i

      module_function

      # @return [Array<String>] citations after a full stop belong to the sentence before them
      def sentences(text)
        text.to_s.scan(SENTENCE).map(&:strip).each_with_object([]) do |part, whole|
          whole.any? && whole.last.match?(SHORT) ? whole[-1] = "#{whole.last} #{part}" : whole << part
        end.reject(&:empty?)
      end

      # @return [Array<String>] the words that matter, without their endings, each once
      def words(text)
        text.to_s.downcase.scan(/[\p{L}\p{N}][\p{L}\p{N}'-]*/).reject { STOPWORDS[it] || it.size < 2 }.map { stem(it) }.uniq
      end

      # "Drugs" and "drug", "studies" and "study" are one word. No more than that.
      def stem(word) = word.delete_suffix("'s").sub(/ies\z/, 'y').sub(/(?<=[^su])s\z/, '')

      # @return [Array<String>] numbers as digits, "1,093" as "1093" and "75.0" as "75"
      def numbers(text) = text.to_s.gsub(NAMED, ' ').scan(NUMBER).map { it.gsub(/,(?=\d{3}(?!\d))/, '').sub(/(\.\d*?)0+\z/, '\1').delete_suffix('.') }.uniq

      # "Twenty-seven participants" has 27 in it. Abstracts write numbers out where a sentence begins.
      #
      # @return [Array<String>]
      def spelled(text)
        text.to_s.scan(SPELLED).map do |ten, unit, small|
          (small ? UNITS.index(small.downcase) : ((TENS.index(ten.downcase) + 2) * 10) + UNITS.index(unit.to_s.downcase).to_i).to_s
        end.uniq
      end

      # @return [String] letters and numbers only, to compare what was copied with where it is from
      def plain(text) = text.to_s.downcase.gsub(/[^\p{L}\p{N}]+/, ' ').strip

      # @return [Boolean] whether half of the longer words of +claim+ are in +passage+, whatever their endings
      def akin?(claim, passage)
        stems = ->(text) { plain(text).scan(/\p{L}{5,}/).map { it[0, 5] }.uniq }
        words = stems[claim]
        words.any? && (words & stems[passage]).size * 2 >= words.size
      end

      # What a robot calls the subject, in no more words than the question has: asked about
      # leukemia, it would count only "acute myeloid leukemia", and nobody would know.
      #
      # @return [String] +subject+ as it is when the question has none of its words
      def as_asked(subject, question)
        known = words(question)
        kept  = subject.to_s.split.select { |word| words(word).intersect?(known) }
        kept.empty? ? subject.to_s : kept.join(' ')
      end

      # The sentences of a text that share most with some words, in the order of the text
      #
      # @param wanted [String] a question, a search or a claim
      # @return [Array<String>]
      def closest(text, wanted, count = 1)
        keys  = words(wanted)
        parts = sentences(text)
        best  = parts.each_index.max_by(count) { [(words(parts[it]) & keys).size + (2 * (numbers(parts[it]) & numbers(wanted)).size), -it] }
        best.sort.map { parts[it] }
      end

      # @return [Float] share of +wanted+'s words that are in +text+
      def shared(text, wanted)
        keys = words(wanted)
        keys.empty? ? 0.0 : (words(text) & keys).size.fdiv(keys.size)
      end

      def shorten(text, max) = text.length > max ? "#{text[0, max - 1].rstrip}…" : text
      def list(items) = items.size < 2 ? items.join : "#{items[..-2].join(', ')} and #{items.last}"
      def plural(number, one, many = "#{one}s") = "#{number} #{number == 1 ? one : many}"
    end
  end
end
