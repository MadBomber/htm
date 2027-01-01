# frozen_string_literal: true

class HTM
  module Robots
    # How a team shows memories to its robot: one entry per node with how
    # it is known, when it happened, how often it was recalled (used) and
    # stated (said), its tags and its content on one line.
    #
    # @example
    #   HTM::Robots::NodeBrief.lines([12, 15])
    #   # => "<material>\n- id 12 (stated, occurred 2026-03-01, used 2x, said 3x, tags: db)\n  We use pgvector\n..."
    #
    module NodeBrief
      # Characters of content an entry shows
      CONTENT_LENGTH = 800

      module_function

      # @param ids [Array<Integer>] the nodes, listed in id order
      # @return [String] one entry per node, between the marks of HTM::Material
      def lines(ids) = HTM::Material.mark(HTM::Models::Node.where(id: ids).order(:id).all.map { entry(it) }.join("\n"))

      # "- id 12 (stated, occurred 2026-03-01, used 2x, said 3x, tags: a, b)\n  content"
      def entry(node)
        "- id #{node.id} (#{knowledge_label(node)}, #{time_label(node)}, used #{node.access_count}x, " \
          "said #{node.restated_count}x, " \
          "tags: #{HTM::ReservedTags.here.without(node.tag_names).sort.join(', ')})\n  #{excerpt(node.content, CONTENT_LENGTH)}"
      end

      # The start of a stored text, on one line, as it goes into a prompt
      #
      # @param text [String, nil]
      # @param length [Integer] most characters, before the filter
      # @return [String]
      def excerpt(text, length) = HTM.config.prompt_text(text.to_s.strip.gsub(/\s+/, ' ')[0, length])

      # How the node is known: "stated", "inferred, confidence 0.60", ...
      def knowledge_label(node)
        word       = HTM::Epistemics::WORDS.fetch(node.epistemic_status)
        confidence = node.confidence
        confidence ? format('%<word>s, confidence %<confidence>.2f', word:, confidence:) : word
      end

      # When the node's event happened and, when different, when it was recorded
      def time_label(node)
        occurred  = day(node.occurred_at)
        recorded  = day(node.created_at)
        until_day = day(node.occurred_until)
        occurred = "#{occurred}..#{until_day}" if until_day && until_day != occurred
        occurred == recorded ? "occurred #{occurred}" : "occurred #{occurred}, recorded #{recorded}"
      end

      # @return [String, nil] "YYYY-MM-DD"
      def day(time) = time&.strftime('%Y-%m-%d')
    end
  end
end
