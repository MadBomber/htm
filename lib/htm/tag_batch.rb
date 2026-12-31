# frozen_string_literal: true

require_relative 'errors'

class HTM
  # Tags of several texts from one reply of the tag model.
  #
  # The texts are shown to the model numbered, and it answers with one
  # numbered line per text:
  #
  #   [1] database:postgresql, performance:indexing
  #   [2] NONE
  #
  # The numbers are what keeps a tag on the right text. A reply that does not
  # have every number exactly once, each with an answer, is refused as a
  # whole: nothing in it can be trusted to belong where it says.
  #
  module TagBatch
    # A numbered line: "[2] travel:camping, family:parenting"
    LINE = /\A\[(\d+)\]:?\s*(.+)\z/

    class << self
      # The texts as the prompt shows them
      #
      # @param texts [Array<String>]
      # @return [String] one "[n] text" line per text
      #
      def numbered(texts)
        texts.each.with_index(1).map { |text, number| "[#{number}] #{text.gsub(/\s+/, ' ').strip}" }.join("\n")
      end

      # The tag lists in a reply, one per text, in the order of the texts
      #
      # @param reply [String, Array<Array<String>>] numbered lines, or one
      #   list per text from a custom extractor
      # @param count [Integer] texts asked about
      # @return [Array<Array<String>>] exactly +count+ lists of raw tags
      # @raise [HTM::TagError] when the reply does not answer for each text once
      #
      def lists(reply, count)
        lists = reply.is_a?(Array) ? reply : numbered_lists(reply.to_s)
        return lists if lists.size == count && lists.all?(Array)

        raise HTM::TagError, "Batch tag reply does not hold one list for each of #{count} texts"
      end

      private

      # The lists in the order of their numbers; [] unless the numbers are 1,
      # 2, 3 and so on, each once. Lines without a number, or with a number
      # and nothing else, do not count.
      def numbered_lists(text)
        answers = text.each_line.filter_map { it.strip.match(LINE)&.captures }.sort_by { |number, _tags| number.to_i }
        return [] unless answers.map(&:first) == [*1..answers.size].map(&:to_s)

        answers.map { |_number, tags| tags.split(',').map(&:strip) }
      end
    end
  end
end
