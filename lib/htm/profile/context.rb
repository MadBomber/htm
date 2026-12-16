# frozen_string_literal: true

class HTM
  class Profile
    # A profile as the head of a context: a header line and one line per
    # entry, cut to a token budget by whole entries.
    module Context
      # The text, what it costs, and how many entries it shows and leaves out
      Block = Data.define(:text, :token_count, :shown, :dropped) do
        # @return [Boolean] whether there is nothing to show
        def empty? = text.empty?

        # The block, then what fits the rest of the budget. A block cut to
        # fit the budget is the whole context.
        #
        # @param max_tokens [Integer] the budget of the block and what follows it
        # @yieldparam remaining [Integer] tokens left after the block
        # @yieldreturn [String] what follows the block
        # @return [String]
        def ahead_of(max_tokens)
          return text if dropped.positive?

          [text, yield(max_tokens - token_count)].reject(&:empty?).join("\n\n")
        end
      end

      module_function

      # The header and as many leading lines as fit the budget. A line is
      # never cut: when the whole profile does not fit, lines are left out
      # from the end, and when not even the header and the first line fit,
      # the block is empty. The budget is never exceeded.
      #
      # @param header [String]
      # @param lines [Array<String>] one per entry, most important first
      # @param max_tokens [Integer, nil] the budget; nil for no limit
      # @param counter [#call] counts the tokens of a text
      # @return [Block]
      def block(header, lines, max_tokens = nil, counter: HTM.method(:count_tokens))
        total = lines.size
        total.downto(1) do |shown|
          text   = [header, *lines.first(shown)].join("\n")
          tokens = counter.call(text)
          return Block.new(text:, token_count: tokens, shown:, dropped: total - shown) if max_tokens.nil? || tokens <= max_tokens
        end
        Block.new(text: '', token_count: 0, shown: 0, dropped: total)
      end
    end
  end
end
