# frozen_string_literal: true

class HTM
  # HTM's provenance API: confirming memories, judging when something was
  # first mentioned, and walking a memory's timeline; plus the supersede and
  # evidence handling behind HTM#remember. Mixed into HTM; relies on the
  # host's @long_term_memory, @working_memory, @robot_id,
  # #update_robot_activity and #find_node!.
  module KnowledgeMemory
    # Confirm a memory: upgrade it to asserted on the strength of other
    # memories. Each evidence node gets a confirms link to it that keeps the
    # status it had before.
    #
    # @param node_id [Integer] the active node to confirm
    # @param evidence [Integer, Array<Integer>] nodes that confirm it (at least one)
    # @param reason [String, nil] why the evidence settles it
    # @param confidence [Float, nil] the node's new confidence (unchanged when nil)
    # @return [Hash] { node_id:, epistemic_status:, prior_status:, confidence:, evidence: }
    # @raise [ValidationError] without evidence, or for unknown evidence or a bad confidence
    # @raise [NotFoundError] when the node is not active
    #
    # @example
    #   htm.confirm(88, evidence: 91, reason: "Alice said so herself")
    #
    def confirm(node_id, evidence:, reason: nil, confidence: nil)
      result = HTM::Epistemics.confirm(node_id, evidence:, reason:, confidence: HTM::Epistemics.confidence!(confidence),
                                                robot_id: @robot_id)
      @long_term_memory.clear_cache!
      update_robot_activity
      result
    end

    # When was something first mentioned, and can memory establish it?
    #
    # Searches for +topic+ and judges the matches: direct evidence is asserted
    # or extracted with a known event time, everything else is indirect. The
    # first mention is established only when no indirect evidence points
    # earlier than the earliest direct match.
    #
    # @param topic [String] what to look for
    # @param strategy [Symbol] search strategy (:fulltext, :vector, :hybrid)
    # @param limit [Integer] matches to judge at most
    # @param timeframe [Object, nil] optional time filter (as for recall)
    # @return [Hash] { topic:, established:, earliest_direct:, earlier_indirect:, earliest_known:, matches: }
    #   (see HTM::Epistemics.first_mention)
    # @raise [ValidationError] for an empty topic or an invalid option
    #
    # @example
    #   answer = htm.first_mention("Alice moved to Berlin")
    #   answer[:established] ? answer[:earliest_direct][:at] : answer[:earlier_indirect]
    #
    def first_mention(topic, strategy: :fulltext, limit: 50, timeframe: nil)
      text = topic.to_s.strip
      raise ValidationError, "first_mention topic cannot be empty" if text.empty?

      ids = search_ids(text, strategy:, limit:, timeframe:)
      update_robot_activity
      { topic: text, **HTM::Epistemics.first_mention(HTM::Models::Node.with_ids(ids).all) }
    end

    # The history of a memory: the states it went through and the changes
    # (supersede, merge, archive) between them, oldest first
    #
    # @param subject [Integer, String] a node id (any node in the history,
    #   retired or not) or a query whose top matches seed the histories
    # @param strategy [Symbol] search strategy for a query (:fulltext, :vector, :hybrid)
    # @param limit [Integer] matches to seed from for a query
    # @param max_depth [Integer] links to follow at most from each seed
    # @return [Array<Hash>] one { node_ids:, entries: } per distinct history;
    #   entries are the states and transitions described in HTM::Timeline
    # @raise [ValidationError] for an empty subject or an invalid option
    # @raise [NotFoundError] for an unknown node id
    #
    # @example
    #   htm.timeline("where does Alice live").first[:entries].each do |entry|
    #     puts entry[:type] == 'state' ? entry[:content] : "-- #{entry[:transition]}: #{entry[:reason]}"
    #   end
    #
    def timeline(subject, strategy: :fulltext, limit: 5, max_depth: HTM::Timeline::MAX_DEPTH)
      InputValidator.positive_integer!(max_depth, "max_depth")
      seeds = timeline_seeds(subject, strategy:, limit:)
      update_robot_activity
      HTM::Timeline.histories(seeds, max_depth:)
    end

    private

    # How remember's content is known
    #
    # @return [Hash] { status:, confidence:, evidence: }
    # @raise [ValidationError] for an unknown status or evidence id, or a bad confidence
    def knowledge(status, confidence, evidence)
      ids = InputValidator.known_nodes!(InputValidator.node_ids!(evidence, "evidence"), HTM::Models::Node.with_deleted,
                                        "evidence: no node")
      { status: HTM::Epistemics.status!(status), confidence: HTM::Epistemics.confidence!(confidence), evidence: ids }
    end

    # What remember(supersedes:) retires and why
    #
    # @return [Hash] { ids:, reason:, transition: }
    # @raise [ValidationError] for an invalid or inactive id, or an unknown transition
    def supersede_change(supersedes, reason:, transition:)
      ids = InputValidator.known_nodes!(InputValidator.node_ids!(supersedes, "supersedes"), HTM::Models::Node,
                                        "supersedes: no active node")
      { ids:, reason: reason&.to_s, transition: InputValidator.transition!(transition) }
    end

    # Retires each of change[:ids] in favor of node +node_id+
    def supersede_all(node_id, change)
      ids = change[:ids]
      return if ids.empty?
      raise ValidationError, "a memory cannot supersede itself (node #{node_id})" if ids.include?(node_id)

      ids.each do |stale_id|
        HTM::Robots::Actions.supersede_node(stale_id:, current_id: node_id, reason: change[:reason],
                                            transition: change[:transition], robot_id: @robot_id)
        @working_memory.remove(stale_id)
      end
      @long_term_memory.clear_cache!
    end

    # Node ids a timeline starts from: the node a numeric subject names, or
    # the top matches of a query
    def timeline_seeds(subject, **search)
      text = subject.to_s.strip
      raise ValidationError, "Timeline subject cannot be empty" if text.empty?
      return [find_node!(text.to_i).id] if subject.is_a?(Integer) || text.match?(/\A\d+\z/)

      search_ids(text, **search)
    end

    # Ids of the nodes a raw recall of +text+ finds
    def search_ids(text, **search)
      HTM::RecallQuery.build(text, raw: true, **search).search(@long_term_memory).map { it['id'].to_i }
    end

    # Stores remember's node, retiring what it supersedes and linking its
    # evidence, in one transaction
    #
    # @return [Hash] LongTermMemory#add's row plus :token_count
    def store_node(content, metadata:, event_time:, knowledge:, change:)
      token_count = HTM.count_tokens(content)
      HTM.db.transaction do
        row = @long_term_memory.add(content:, token_count:, robot_id: @robot_id, embedding: nil, metadata:, event_time:,
                                    epistemic_status: knowledge[:status], confidence: knowledge[:confidence])
        node_id = row[:node_id]
        supersede_all(node_id, change)
        HTM::Epistemics.record_evidence(node_id, knowledge[:evidence], process: :caller, robot_id: @robot_id)
        row.merge(token_count:)
      end
    end
  end
end
