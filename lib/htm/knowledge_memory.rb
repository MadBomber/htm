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
    # A topic that is the name or an alias of one entity memory knows is
    # answered from the entity index instead of a search: the matches are the
    # earliest nodes mentioning the entity under any name, and the answer
    # says which entity it took the topic for. A topic is free text: a
    # number in it ("2024") is a word to search for, never an entity id.
    #
    # @param topic [String] what to look for
    # @param strategy [Symbol] search strategy (:fulltext, :vector, :hybrid); unused for an entity
    # @param limit [Integer] matches to judge at most
    # @param timeframe [Object, nil] optional time filter (as for recall)
    # @return [Hash] { topic:, entity:, established:, earliest_direct:, earlier_indirect:, earliest_known:, matches: }
    #   (see HTM::Epistemics.first_mention); entity is { id:, name:, type: }, or nil for a searched topic
    # @raise [ValidationError] for an empty topic or an invalid option
    #
    # @example
    #   answer = htm.first_mention("Alice moved to Berlin")
    #   answer[:established] ? answer[:earliest_direct][:at] : answer[:earlier_indirect]
    #
    # @example When did we first hear of an entity?
    #   htm.first_mention("Globex")[:earliest_known]
    #
    def first_mention(topic, strategy: :fulltext, limit: 50, timeframe: nil)
      text = topic.to_s.strip
      raise ValidationError, "first_mention topic cannot be empty" if text.empty?

      named = HTM::EntityLookup::ByName.find(text)
      nodes = named ? first_entity_nodes(named, limit:, timeframe:) : found_nodes(text, strategy:, limit:, timeframe:)
      update_robot_activity
      { topic: text, entity: named && HTM::EntityMemory::Facts.brief(named), **HTM::Epistemics.first_mention(nodes) }
    end

    # The history of a memory: the states it went through and the changes
    # (supersede, merge, archive) between them, oldest first
    #
    # With entity: the timeline is the entity's: one history holding its
    # latest active nodes (HTM::EntityMemory::TIMELINE_NODES at most, under
    # any of its names) and the states those nodes replaced, in event-time
    # order.
    #
    # @param subject [Integer, String, nil] a node id (any node in the history,
    #   retired or not) or a query whose top matches seed the histories
    # @param entity [String, Integer, HTM::Models::Entity, nil] instead of a subject:
    #   the entity (name, alias, id or record) whose history to tell
    # @param strategy [Symbol] search strategy for a query (:fulltext, :vector, :hybrid)
    # @param limit [Integer] matches to seed from for a query
    # @param max_depth [Integer] links to follow at most from each seed
    # @return [Array<Hash>] one { node_ids:, entries: } per distinct history (one in all
    #   for an entity; none when nothing active mentions it); entries are the states and
    #   transitions described in HTM::Timeline
    # @raise [ValidationError] for an empty subject, both a subject and an entity, or an invalid option
    # @raise [NotFoundError] for an unknown node id or entity
    # @raise [EntityError] for an entity name several entities share
    #
    # @example
    #   htm.timeline("where does Alice live").first[:entries].each do |entry|
    #     puts entry[:type] == 'state' ? entry[:content] : "-- #{entry[:transition]}: #{entry[:reason]}"
    #   end
    #
    # @example Everything about an entity, in the order it happened
    #   htm.timeline(entity: "Alice Chen").first[:entries]
    #
    def timeline(subject = nil, entity: nil, strategy: :fulltext, limit: 5, max_depth: HTM::Timeline::MAX_DEPTH)
      InputValidator.positive_integer!(max_depth, "max_depth")
      raise ValidationError, "timeline takes a subject or entity:, not both" if entity && subject

      histories = entity ? entity_histories(entity, max_depth) : query_histories(subject, max_depth, strategy:, limit:)
      update_robot_activity
      histories
    end

    # The memories of one session, in the order they were remembered
    #
    # Propositions extracted from them are left out: they restate the session.
    # recall(session:) finds those too.
    #
    # @param id [String] the session
    # @return [Array<HTM::Models::Node>] active nodes
    # @raise [ValidationError] for a blank id
    #
    # @example
    #   htm.session_nodes(conversation.id).map(&:content)
    #
    def session_nodes(id)
      session = InputValidator.session!(id) or raise ValidationError, "session cannot be nil"
      HTM::Models::Node.in_session(session).not_extracted_propositions.all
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

    # The histories of a node or of a query's top matches
    def query_histories(subject, max_depth, **search) = HTM::Timeline.histories(timeline_seeds(subject, **search), max_depth:)

    # The one history of an entity: its latest active nodes and the states
    # they replaced. Only older states are followed, so a digest or a merge
    # an entity's node went into does not pull in its unrelated sources.
    #
    # @return [Array<Hash>] the history; none when nothing active mentions the entity
    def entity_histories(entity, max_depth)
      seeds = entity_nodes(entity, limit: HTM::EntityMemory::TIMELINE_NODES).map(&:id)
      seeds.empty? ? [] : [HTM::Timeline.history(seeds, max_depth:, direction: :older)]
    end

    # The nodes a search for +text+ finds
    def found_nodes(text, **search) = HTM::Models::Node.with_ids(search_ids(text, **search)).all

    # The earliest nodes mentioning +entity+
    #
    # @raise [ValidationError] for an invalid limit or timeframe
    def first_entity_nodes(entity, limit:, timeframe:)
      InputValidator.positive_integer!(limit, "limit")
      filters = HTM::EntityMemory::Facts.node_filters(timeframe: timeframe == :auto ? nil : timeframe)
      filters.apply(entity.nodes).order(:occurred_at, HTM::Models::Node::ID).limit(limit).all
    end

    # Runs a recall. Unless it only looks (observe: false), what it finds joins
    # working memory and, while the recall log is on, is logged.
    #
    # @param query [RecallQuery]
    # @return [Array<Hash>] the nodes found (before RecallQuery#present)
    def recalled(query)
      nodes = query.search(@long_term_memory)
      hold(nodes) if query.observe
      query.complete(nodes).tap { query.log(it, robot_id: @robot_id) }
    end

    # Puts recalled nodes in working memory and marks the robot active
    #
    # @param nodes [Array<Hash>] search rows, without earlier states: those never go there
    def hold(nodes)
      # Evict if needed. A row added later may evict one added earlier, so mark them at the end.
      nodes.each { add_to_working_memory(it) }
      @long_term_memory.mark_recalled(robot_id: @robot_id, node_ids: @working_memory.held(nodes.map { it['id'] }))
      update_robot_activity
    end

    # Ids of the nodes a raw recall of +text+ finds
    def search_ids(text, **search)
      HTM::RecallQuery.build(text, raw: true, **search).search(@long_term_memory).map { it['id'].to_i }
    end

    # Stores remember's node, retiring what it supersedes and linking its
    # evidence, in one transaction
    #
    # @return [Hash] LongTermMemory#add's row plus :token_count
    def store_node(content, knowledge:, change:, session:, **details)
      token_count = HTM.count_tokens(content)
      HTM.db.transaction do
        row = @long_term_memory.add(content:, token_count:, robot_id: @robot_id, embedding: nil, session_id: session, **details,
                                    epistemic_status: knowledge[:status], confidence: knowledge[:confidence])
        node_id = row[:node_id]
        supersede_all(node_id, change)
        HTM::Epistemics.record_evidence(node_id, knowledge[:evidence], process: :caller, robot_id: @robot_id)
        row.merge(token_count:)
      end
    end
  end
end
