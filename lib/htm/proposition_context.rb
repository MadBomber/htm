# frozen_string_literal: true

class HTM
  # What the proposition extractor is shown beside a node's content, so that
  # each fact it extracts can stand on its own:
  #
  # - preceding_context: the text just before the node, for resolving
  #   references ("it", "that change"); nothing is extracted from it
  # - observed_on: when the node's content happened (occurred_at), the
  #   anchor for rewriting "yesterday" as a date
  # - speaker: who said the content, when the caller recorded it
  # - existing: the nearest propositions already stored, for avoiding
  #   duplicates
  #
  # Preceding context is known for a file chunk only (the previous chunk of
  # the same file). The schema has no sessions, so the messages before a
  # remembered conversation turn are not found here; a caller who has them
  # passes them to HTM::PropositionService.extract itself.
  #
  # @see HTM::PropositionService
  # @see HTM::Jobs::GeneratePropositionsJob
  #
  module PropositionContext
    # What marks a preceding context that was cut
    ELLIPSIS = '...'

    class << self
      # The extraction context of a node
      #
      # @param node [HTM::Models::Node]
      # @return [Hash] preceding_context: [String], observed_on: [Time],
      #   speaker: [String, nil], existing: [Array<String>]
      #
      def for(node)
        { preceding_context: preceding_context(node), observed_on: node.occurred_at,
          speaker: speaker(node), existing: existing(node) }
      end

      # The end of the text just before a node: for a file chunk, the
      # previous chunk of its file
      #
      # @param node [HTM::Models::Node]
      # @param limit [Integer] most characters to return; 0 for none
      #   (default: proposition.context_limit)
      # @return [String] "" when nothing precedes the node
      #
      def preceding_context(node, limit: HTM.config.proposition_context_limit)
        return '' unless limit.positive?

        tail(previous_chunk(node)&.content, limit)
      end

      # The active chunk just before a file chunk in its file
      #
      # @param node [HTM::Models::Node]
      # @return [HTM::Models::Node, nil] nil for the first chunk and for a
      #   node that is not a file chunk
      #
      def previous_chunk(node)
        source_id = node.source_id
        position = node.chunk_position
        return unless source_id && position

        HTM::Models::Node.where(source_id:).where { chunk_position < position }.reverse(:chunk_position).first
      end

      # The last +limit+ characters of a text, starting at a word when the
      # text had to be cut. The end is kept because what a reference points
      # at is usually close before it.
      #
      # @param text [String, nil]
      # @param limit [Integer]
      # @return [String] the whole text when it fits; ELLIPSIS before a cut one
      #
      def tail(text, limit)
        whole = text.to_s.strip
        return whole if whole.length <= limit

        "#{ELLIPSIS}#{whole[-limit..].sub(/\A\S*\s+/, '')}"
      end

      # Who said a node's content: its metadata.speaker, set by the caller
      # (remember(text, metadata: { speaker: "user" }))
      #
      # @param node [HTM::Models::Node]
      # @return [String, nil]
      #
      def speaker(node)
        name = (node.metadata || {})['speaker'].to_s.strip
        name unless name.empty?
      end

      # The stored propositions nearest a node by embedding. It costs one
      # vector query, so it is off unless proposition.existing_limit is
      # set; a node that has no embedding yet has none.
      #
      # @param node [HTM::Models::Node]
      # @param limit [Integer] most propositions to return; 0 for none
      #   (default: proposition.existing_limit)
      # @return [Array<String>] nearest first
      #
      def existing(node, limit: HTM.config.proposition_existing_limit)
        embedding = node.embedding if limit.positive?
        return [] if embedding.nil? || embedding.empty?

        HTM::Models::Node.propositions.exclude(id: node.id)
                         .nearest_neighbors(:embedding, embedding).limit(limit).select_map(:content)
      end
    end
  end
end
