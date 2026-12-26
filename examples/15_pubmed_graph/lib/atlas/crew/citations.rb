# frozen_string_literal: true

require_relative 'evidence'

module Atlas
  module Crew
    # One sentence of an answer
    #
    # text: with its citations in place, one memory each ("[12][15] [chart 1]")
    # verdict: supported; corrected (the skeptic put it right, and that was checked as well; was: what it said before);
    #   partly; unsupported; or nil while nobody has checked it
    # quotes: memory id => the words in it that the skeptic found to say this
    # status:  the weakest status of what it cites, in HTM's words; inferred when it cites nothing
    Claim = Data.define(:number, :text, :cites, :charts, :verdict, :why, :status, :was, :quotes) do
      def initialize(verdict: nil, why: nil, status: nil, was: nil, quotes: {}, **) = super

      def cited? = cites.any? || charts.any?
      # Checked against its sources, and they say it
      def holds? = %w[supported corrected].include?(verdict)
      # Without its citations and its asterisks: what it says
      def plain  = text.gsub(Answer::CITATION, '').gsub('**', '').squeeze(' ').gsub(/ (?=[.,;:])/, '').strip
      # Whether it says what the memory lacks, which no source can prove
      def lack?  = plain.match?(Answer::LACK)
    end

    # What the writer wrote, taken apart into sentences whose citations can be
    # checked. Nothing here asks a model.
    class Answer
      CITATION = /\[\s*(?:chart\s*)?#?\d+(?:\s*[,;]\s*(?:chart\s*)?#?\d+)*\s*\]/i
      UNKNOWN  = 'The memory does not answer this.'
      LACK     = /\A\W*(?:(?:the|these|this|those|available|provided|given)\s+){0,3}(?:memor(?:y|ies)|sources?|articles?|evidence|abstracts?)\s+(?:here\s+|available\s+)?
                  (?:do(?:es)?\s+not|don't|doesn't|cannot|can't|did\s+not|lacks?|(?:is|are|has|have|gives?|says?|contains?|offers?)\s+(?:no|not|nothing)\b)
                 |\A\W*(?:no|none\s+of\s+the|there\s+(?:is|are)\s+no)\s+(?:\w+\s+){0,2}(?:memor(?:y|ies)|sources?|articles?|evidence|stud(?:y|ies)|information|data)\b/ix
      # "Answer:" in front of the answer
      LABEL    = /\A\W*(?:short\s+)?answer\W*:\W*\s*/i

      # A model that is kept from thinking sometimes does it aloud: "Let me write", "Pick 5."
      MUSING   = /\A\W*(?:let\ me\b|let's\b|wait\b|okay\b|hmm|actually,|i(?:'ll|'m|\ will|\ need|\ should|\ must|\ can|\ have)\b|(?:first|next|opening)\ sentence|format\b|bullets?\b|
                  pick\ \d|no\ headings|question\b\W*:|the\ (?:question|user|answer|writer|instructions?)\b|(?:that's|that\ is|only)\ \d+\ bullets|also\W*\z|now\ (?:the|write))/ix

      # @return [Boolean] whether +text+ is a model talking to itself, or going on without end
      def self.rambling?(text) = text.match?(%r{</?think>}i) || text.lines.flat_map { Text.sentences(it.sub(/\A\s*(?:[-*•]|\d+[.)])\s+/, '')) }.then { |said| said.size > 12 || said.any? { it.match?(MUSING) } }

      # @return [String] what is left when that is taken out: the last try, without the talk
      def self.sober(text)
        text = text.split(%r{</?think>}i).last.to_s
        kept = text.lines.map { |line| line[/\A\s*(?:[-*•]|\d+[.)])\s+/].then { |dash| "#{dash}#{Text.sentences(line.delete_prefix(dash.to_s)).grep_v(MUSING).join(' ')}" } }
        kept.reject { it.match?(/\A\s*[-*•]?\s*\z/) }.uniq.first(6).join("\n").sub(/\n(?=[^\s\-*•])/, "\n\n")
      end

      POINTS   = /\b(?:(?:in|of|from)\s+)?(?:that|this|the\s+same)\s+(?:\w+\s+)?(?:trial|study|cohort|programme|program|group|analysis|report)\b|\Athe\s+(?:trial|study|authors?)\b/i

      Block = Data.define(:type, :claims)

      attr_reader :blocks, :dropped, :removed

      # @param text [String] Markdown: paragraphs, lists, headings and bold
      # @param pool [#[]] gives the Evidence with an id, or nil: that citation is dropped
      # @param charts [Array<Integer>] numbers of the charts there are
      # @param only [Integer, nil] the one chart the writer was given, and nothing else: each sentence rests on it
      def initialize(text, pool:, charts: [], only: nil)
        @pool    = pool
        @charts  = charts
        @dropped = []
        @removed = []
        @blocks  = parse(text.to_s.sub(LABEL, ''))
        settle { it.cited? || it.lack? ? it : it.with(text: it.text.sub(/(?<stop>[.!?]?)\z/, " [chart #{only}]\\k<stop>"), charts: [only]) } if only
        say_unknown if opening&.lack?
      end

      def claims      = blocks.flat_map(&:claims)
      def opening     = blocks.first&.claims&.first
      def cited_ids   = claims.flat_map(&:cites).uniq
      def article_ids = cited_ids.filter_map { @pool[it]&.article_id }.uniq
      def empty?      = claims.empty?
      # Whether the answer is that the memory has none
      def unknown?    = opening&.plain == UNKNOWN
      # All there is to check: not the sentence that is ours
      def statements  = claims.reject { it.plain == UNKNOWN }

      # Takes the skeptic's verdicts. A claim it put right is replaced, one that
      # its sources support in part is marked, one they do not support goes.
      #
      # @param verdicts [Hash{Integer => Hash}] claim number => { verdict:, why:, quotes:, text: of a corrected claim, with citations }
      # @param facts [Hash{Integer => String}] what each chart says
      # @return [self]
      def judge(verdicts, facts = {})
        settle { |claim| verdicts[claim.number]&.then { judged(claim, facts, **it) } || claim }
        gone     = claims.select { it.verdict == 'unsupported' }
        @removed.concat(gone)
        @blocks  = blocks.map { |block| block.with(claims: block.claims - gone) }.reject { it.claims.empty? }
        self
      end

      # Puts a sentence of our own where the opening was, since nothing answers the question
      def say_unknown
        say = Claim.new(number: 0, text: UNKNOWN, cites: [], charts: [], status: 'inferred')
        # "No memory reports it" is the same again, and nothing can be held against it
        kept    = blocks.map { |block| block.with(claims: block.claims.reject(&:lack?)) }.reject { it.claims.empty? }
        @blocks = [Block.new(type: 'p', claims: [say]), *kept]
        self
      end

      # @param claim [Claim]
      # @param facts [Hash{Integer => String}] what each chart says
      # @return [Array<String>] the numbers in it that none of its sources has
      def strange_numbers(claim, facts = {})
        return [] unless claim.cited?

        said = [*claim.cites.map { @pool[it].then { |source| "#{source.title} #{source.year} #{source.text} #{source.whole}" } }, *claim.charts.map { facts[it] }].join(' ')
        Text.numbers(claim.plain) - Text.numbers(said) - Text.spelled(said)
      end

      # Each sentence is true of its own source, but "in that trial" ties it to the one before
      #
      # @param claim [Claim]
      # @return [String, nil] the words that point to a study other than the one it cites
      def astray(claim)
        words  = claim.plain[POINTS] or return
        before = claims.take_while { it.number != claim.number }.reverse.find(&:cited?) or return
        words if (articles(claim) & articles(before)).empty?
      end

      # @param text [String] with citations
      # @return [Claim] as if the writer had written it
      def claim(text, number)
        cites, charts = [], []
        text = text.gsub(CITATION) { |group| group.scan(/(chart\s*)?#?(\d+)/i).map { |chart, id| keep(id.to_i, chart ? charts : cites, chart) }.join }
        Claim.new(number:, text: text.gsub(/\s+([.,;:])/, '\1').squeeze(' ').strip, cites: cites.uniq, charts: charts.uniq, status: status(cites))
      end

      # What became of the statements. "stated" are all that are shown.
      #
      # @return [Hash{Symbol => Integer}]
      def counts
        found = statements.map(&:verdict).tally
        { stated: statements.size, supported: found['supported'].to_i, corrected: found['corrected'].to_i, partly: found['partly'].to_i,
          unchecked: found[nil].to_i, removed: removed.size }
      end

      # The number of each cited memory, the same on the page, in its list and
      # in the Markdown: memories of one article share one
      #
      # @return [Hash{Integer => Integer}] memory id => number
      def numbers
        articles = Hash.new { |hash, key| hash[key] = hash.size + 1 }
        cited_ids.to_h { [it, articles[@pool[it].article_id || it]] }
      end

      # @return [Array<Hash>] every cited memory
      def sources = claims.each_with_object({}) { |claim, found| claim.cites.each { found[it] ||= @pool[it].card(claim.plain) } }.values

      # @return [Hash] for the page
      def to_h
        { blocks: blocks.map { { type: it.type, claims: it.claims.map { |claim| card(claim) } } }, removed: removed.map { card(it) }, dropped:,
          sources:, numbers:, article_ids:, counts:, unknown: unknown? }
      end

      # What is not certain is said beside the sentence, since a copy has no colours
      #
      # @param question [String]
      # @return [String] Markdown whose references are the articles
      def markdown(question)
        parts = blocks.chunk_while { |one, other| one.type == 'li' && other.type == 'li' }
        text  = parts.map { |part| part.map { markdown_block(it) }.join("\n") }.join("\n\n")
        ["# #{question}", text, (summary if statements.any?), *references].compact.join("\n\n")
      end

      # @return [String] what was checked, in one sentence
      def summary
        count = counts
        parts = ["#{count[:supported] + count[:corrected]} of #{Text.plural(count[:stated], 'statement')} #{count[:stated] == 1 ? 'was' : 'were'} checked against the sources and supported"]
        parts << "#{count[:partly]} only in part" if count[:partly].positive?
        parts << "#{count[:unchecked]} not checked" if count[:unchecked].positive?
        "_Written by a language model from PubMed abstracts. #{parts.join(', ')}._"
      end

      private

      def articles(claim) = claim.cites.map { @pool[it].article_id || it } + claim.charts.map { "chart #{it}" }

      # A number that is in no source stays a flaw, whatever the skeptic says
      def judged(claim, facts, verdict:, why: nil, quotes: {}, text: nil)
        judged = verdict == 'corrected' ? self.claim(text, claim.number).with(was: claim.text) : claim
        odd    = strange_numbers(judged, facts)
        return claim.with(verdict: 'partly', why: judged.equal?(claim) ? "#{Text.list(odd)} #{odd.one? ? 'is' : 'are'} not in what it cites." : why) if odd.any? && verdict != 'unsupported'

        judged.with(verdict:, why:, quotes:)
      end

      # Each citation with the sentence that this claim rests on, not another claim's
      def card(claim)
        quotes = claim.cites.to_h do |id|
          quote = claim.quotes[id] || claim.quotes.find { |other, _| @pool[other]&.article_id == @pool[id].article_id }&.last
          [id, quote ? @pool[id].sentence_with(quote) : Text.shorten(@pool[id].sentence(claim.plain), 600)]
        end
        claim.to_h.merge(quotes:)
      end

      def settle
        @blocks = blocks.map { |block| block.with(claims: block.claims.map { yield it }) }
        self
      end

      def parse(text)
        number = 0
        paragraphs(text).map do |type, line|
          Block.new(type:, claims: Text.sentences(line).map { claim(it, number += 1) }.reject { it.plain.match?(/\A\W*\z/) })
        end.reject { it.claims.empty? }
      end

      # @return [Array<Array(String, String)>] type (p, li or h) and text; lines of one paragraph are joined
      def paragraphs(text)
        text.split(/\n\s*\n/).flat_map do |part|
          part.lines.map(&:strip).reject(&:empty?).each_with_object([]) do |line, found|
            case line
            when /\A(?:[-*•]|\d+[.)])\s+(.+)/ then found << ['li', Regexp.last_match(1)]
            when /\A\#{1,6}\s+(.+)/           then found << ['h', Regexp.last_match(1)]
            else found.last&.first == 'p' ? found[-1] = ['p', "#{found.last.last} #{line}"] : found << ['p', line]
            end
          end
        end
      end

      # @return [String] the citation, or nothing when there is no such source
      def keep(id, list, chart)
        if chart ? @charts.include?(id) : @pool[id]
          list << id
          chart ? "[chart #{id}]" : "[#{id}]"
        else
          @dropped |= [chart ? "chart #{id}" : id]
          ''
        end
      end

      def status(cites)
        cites.map { @pool[it].status }.max_by { HTM::Epistemics::STATUSES.index(it) } || 'inferred'
      end

      def markdown_block(block)
        text = block.claims.map do |claim|
          said = claim.text.gsub(/(?:\[\d+\])+/) { |group| "[#{group.scan(/\d+/).map { numbers[it.to_i] }.uniq.sort.join(', ')}]" }
          [said, doubt(claim)].compact.join(' ')
        end.join(' ')
        { 'li' => "- #{text}", 'h' => "## #{text}" }.fetch(block.type, text)
      end

      def doubt(claim)
        return if claim.holds? || claim.plain == UNKNOWN

        claim.verdict == 'partly' ? "**(only partly supported: #{claim.why.to_s.delete_suffix('.')})**" : '**(not checked)**'
      end

      def references
        return [] if cited_ids.empty?

        cards = sources.uniq { numbers[it[:id]] }.sort_by { numbers[it[:id]] }
        ['## References', cards.map { "#{numbers[it[:id]]}. #{reference(it)}" }.join("\n")]
      end

      def reference(card)
        link = "https://pubmed.ncbi.nlm.nih.gov/#{card[:pmid]}/" if card[:pmid]
        [card[:title].delete_suffix('.'), [card[:journal], card[:year]].compact.join(', '), link].compact.join('. ')
      end
    end
  end
end
