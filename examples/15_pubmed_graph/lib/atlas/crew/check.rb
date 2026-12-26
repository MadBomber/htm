# frozen_string_literal: true

require_relative 'text'

module Atlas
  module Crew
    # What the skeptic wrote about one claim, read by a program. The skeptic
    # takes the claim apart and copies, for each part, the words of the source
    # that say it. A verdict of "supported" stands only if every part has such
    # words and they are really in the source: a model without time to think
    # agrees too easily, but it cannot invent a quotation unnoticed.
    #
    # verdict: supported, partly or unsupported; quotes: source => words copied from it;
    # answers: false when it said that the claim does not answer the question;
    # loose: it said "supported", and only the copying went wrong; or it says it saw no source, and there was one
    Check = Data.define(:verdict, :why, :fixed, :quotes, :answers, :loose) do
      # @param reply [String] what the skeptic wrote; see Skeptic::PROMPT
      # @param sources [Hash{Integer, String => String}] id or "chart 1" => all of its text
      # @return [Check, nil] nil when there is no verdict in it
      def self.read(reply, sources) = Reading.new(reply, sources).check

      # @param reply [String] of a strict reader; see Skeptic::STRICT
      # @return [Hash, nil] why: and fixed: when it calls the sentence wrong
      def self.fault(reply)
        return unless reply.match?(/^\W*verdict\W+wrong\b/i)

        %w[problem fixed].to_h { |label| [label == 'problem' ? :why : :fixed, reply[/^\W*#{label}\b\W*?[:|]\s*(.+)/i, 1]&.strip] }
      end

      def supported? = verdict == 'supported'
    end

    # See Check.read
    class Reading
      LABEL = /\A\W*(verdict|problem|fixed|answers)\b\W*?\s*[:|]\s*(.+)/i
      # What it writes when it has nothing to say
      EMPTY = %r{\A\W*(?:\z|(?:none|n/?a|nil|empty|nothing|no (?:problem|fix|change)s?|not (?:applicable|needed)|same|leave out|unchanged)(?!\w))}i
      BLIND = /\bno (?:source )?text\b|\b(?:not|never|no text \w+ \w+) (?:supplied|provided|given)\b/i
      # The cell that names the source
      NAMED = /\A\W*(?:source\s*)?(?:chart\s*)?\d+\W*\z/i
      # The heading of a table is no part
      TITLE = %r{yes\W*(?:/|or)\W*no}i
      Part  = Data.define(:text, :yes, :source, :words) do
        def proven? = yes && !source.nil?
      end

      def initialize(reply, sources)
        @sources = sources.transform_values { plain(it) }
        @labels  = {}
        @parts   = []
        reply.to_s.each_line(chomp: true) { read(it) }
      end

      def check
        said = @labels['verdict'].to_s[/supported|partly|unsupported/i]&.downcase
        said = 'unsupported' if @labels['verdict'].to_s.match?(/unsupported|not supported/i)
        return if said.nil?

        verdict = weigh(said)
        Check.new(verdict:, why: (why unless verdict == 'supported'), fixed: label('fixed'), quotes:, answers: !@labels['answers'].to_s.match?(/\A\W*no\b/i),
                  loose: (said == 'supported' && verdict != 'supported' && @parts.all?(&:yes)) || @labels['problem'].to_s.match?(BLIND))
      end

      private

      def read(line)
        return @labels[Regexp.last_match(1).downcase] ||= Regexp.last_match(2).strip if line.match(LABEL)

        cells = line.split('|').map(&:strip).reject(&:empty?)
        return if cells.size < 3 || cells.last.match?(TITLE) || !cells.last.match?(/\A\W*(?:yes|no)\b/i)

        # The line about the question, put among the parts
        return @labels['answers'] ||= cells.last if cells.first.match?(/\A\W*(?:it |claim )?answers?\b.*\b(?:question|asked)|\A\W*answers\W*\z/i)

        yes   = cells.last.match?(/\A\W*yes/i)
        at    = cells[..-2].index { it.match?(NAMED) } || 1
        words = fragments(cells[(at + 1)..-2].join(' '))
        @parts << Part.new(text: cells[0...at].join(' ').gsub(/["“”*]/, '').strip, yes:, words:, source: (home(cells[at], words) if yes))
      end

      # The passages it copied: what is between quotation marks, in pieces where it left something out
      def fragments(cell)
        quoted = cell.scan(/["“]([^"“”]+)["”]/).flatten
        (quoted.empty? ? [cell] : quoted).flat_map { it.split(/…|\.{3}|\[[^\]]*\]/) }.map { plain(it) }.reject(&:empty?)
      end

      # @return [Object, nil] the source that has all of the words: the one it names, or else another
      def home(cell, words)
        return if words.empty?

        named = @sources.keys.select { cell.include?(it.to_s) }
        there = ->(id, passage) { " #{@sources[id]} ".include?(" #{passage} ") }
        whole = (named + @sources.keys).find { |id| words.all? { there[id, it] } }
        # A comparison may take a number from each of two charts
        whole || @sources.keys.find { there[it, words.max_by(&:size)] }.then { |id| id if words.all? { |passage| @sources.keys.any? { there[it, passage] } } }
      end

      def weigh(said)
        return 'supported' if said == 'supported' && @parts.any? && @parts.all?(&:proven?)
        return 'unsupported' if said == 'unsupported' || @parts.none?(&:proven?)

        'partly'
      end

      def why
        label('problem') || @parts.reject(&:proven?).map(&:text).find { !it.empty? }&.then { "Its sources do not say this: #{it.delete_suffix('.')}." } || 'Its sources do not say all of this.'
      end

      def label(name) = @labels[name].to_s.match?(EMPTY) ? nil : @labels[name].gsub(/\A[*\s]+|[*\s]+\z/, '')

      def quotes = @parts.select(&:proven?).group_by(&:source).transform_values { |parts| parts.map { it.words.max_by(&:size) }.max_by(&:size) }

      def plain(text) = Text.plain(text)
    end
  end
end
