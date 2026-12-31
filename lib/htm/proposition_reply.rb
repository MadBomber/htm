# frozen_string_literal: true

class HTM
  # Reads the text a proposition model replies with: which of its lines are
  # propositions, and which only report that there was nothing to extract.
  #
  # The prompts ask for one dash-prefixed line per proposition, or the word
  # NONE. Models add a preamble or a closing remark, and some say in prose
  # that they found nothing; neither is a fact to store.
  #
  # @example
  #   HTM::PropositionReply.lines("Here are the facts:\n- Billing runs on Stripe.")
  #   # => ["Billing runs on Stripe."]
  #   HTM::PropositionReply.lines("NONE")
  #   # => []
  #
  module PropositionReply
    # What a list item starts with: a dash or bullet ("---" is a rule, not
    # an item), an asterisk and a space ("**bold**" is not an item), or a
    # number, a period and a space ("3.5 million" is not an item)
    LIST_MARKER = /\A(?:-(?!-)\s*|•\s*|\*\s+|\d{1,3}[.)]\s+)/

    # The empty answer the prompts ask for, alone ("NONE", "`None`.") or
    # followed by an explanation ("NONE - the text is a greeting")
    EMPTY_ANSWER = /\A[*_`"'(]*none[*_`"')]*\s*(?:[.:(–—]|\s-\s|\z)/i

    # What a model says it did not find: "facts", "extractable propositions"
    finding = /(?:(?:any|extractable|atomic|factual|clear|explicit|specific|verifiable|new)\s+)*
               (?:facts?|propositions?|factual\s+(?:information|statements?|content|claims?))/ix

    # The text a model was given, as it refers to it
    given_text = /(?:the|this|that|your)\s+(?:(?:given|provided|input|above)\s+)?(?:text|input|passage)/i

    # How a missing finding is described: "to extract", "were found"
    outcome = /(?:\s+(?:to\s+(?:be\s+)?extract(?:ed)?
                     |(?:(?:can|could)\s+be\s+|(?:are|is|was|were)\s+)?(?:extracted|found|identified|present)))?/ix

    # Where a non-answer stops: a fact goes on to say something else, as in
    # "There are no facts in dispute" or "No facts were found at the scene"
    closing = /(?:\s+(?:in|from|within)\s+#{given_text})?
               \s*(?:\z|[.;:!(–—]|\s-\s|,?\s+(?:as|because|since)\s+(?:it|#{given_text})\b)/ix

    # Sentences that report there was nothing to extract. Each is anchored to
    # the start of the line and speaks of extraction, or of "the text" itself,
    # so that "There are no backups of the staging database" stays a fact.
    NON_ANSWER_PATTERNS = [
      /\A(?:there\s+(?:is|was)\s+)?nothing\s+to\s+extract#{closing}/i,
      /\A(?:there\s+(?:is|are|was|were)\s+)?no\s+#{finding}#{outcome}#{closing}/i,
      /\A(?:i\s+)?(?:cannot|can't|can\s+not|could\s+not|couldn't|(?:(?:am|was)\s+)?unable\s+to|did\s+not|didn't)
       \s+(?:extract|find|identify)\s+#{finding}#{closing}/ix,
      /\A#{given_text}\s+(?:contains?|has|includes?|provides?|states?)\s+no\s+#{finding}#{outcome}#{closing}/i,
      /\A#{given_text}\s+(?:does\s+not|doesn't)\s+(?:contain|have|include|provide|state)\s+#{finding}#{outcome}#{closing}/i,
      /\A#{given_text}\s+(?:contains|has|includes|is|consists\s+of)\s+(?:only|just)\s+(?:an?\s+)?
       (?:questions?|greetings?|small\s+talk)(?:#{closing}|,|\s+(?:and|or|with|without)\b)/ix
    ].freeze

    class << self
      # The propositions of a reply, without their list markers. When any
      # line is a list item only the list items count; a reply with none is
      # read line by line, for models that ignore the format.
      #
      # @param text [String, nil] the model's reply
      # @return [Array<String>] empty when the model answered NONE
      #
      def lines(text)
        given = text.to_s.split("\n").map(&:strip).reject(&:empty?)
        items = given.grep(LIST_MARKER)
        items = unlisted(given) if items.empty?
        log_dropped(given - items)
        items.map { without_marker(it) }.reject { it.empty? || empty_answer?(it) }
      end

      # The lines of a reply that has no list items: all of them, unless one
      # is the empty answer, which makes the others remarks about it
      #
      # @param given [Array<String>] non-empty lines
      # @return [Array<String>]
      #
      def unlisted(given) = given.any? { empty_answer?(it) } ? [] : given

      # @param line [String] a line of a reply
      # @return [String] the line without its bullet and number
      #
      def without_marker(line) = line.sub(LIST_MARKER, '').sub(/\A\d{1,3}[.)]\s+/, '').strip

      # @param line [String]
      # @return [Boolean] true for NONE, whatever its case and punctuation
      #
      def empty_answer?(line) = line.match?(EMPTY_ANSWER)

      # @param line [String] a line without its list marker
      # @return [Boolean] true when it reports that there was nothing to extract
      #
      def non_answer?(line) = empty_answer?(line) || NON_ANSWER_PATTERNS.any? { line.match?(it) }

      private

      def log_dropped(lines)
        lines.each { |line| HTM.logger.debug "PropositionReply: Not a list item, skipping: #{line[0..50]}" }
      end
    end
  end
end
