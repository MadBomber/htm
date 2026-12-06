# frozen_string_literal: true

require_relative 'tool'

class HTM
  module MCP
    # Tool: Get one memory node in full
    class GetNodeTool < Tool
      read_only!
      description "Get a memory node by ID: content, tags, metadata, event time (occurred_at, validity), status " \
                  "(current, superseded, merged, archived, deleted), links to other nodes, timestamps, access count, " \
                  "embedding status, proposition flag and source file. Finds soft-deleted nodes too."

      arguments do
        required(:node_id).filled(:integer).description("The ID of the node")
      end

      def call(node_id:)
        log_info "GetNodeTool called: node_id=#{node_id}"

        guarded do
          node      = find_node!(node_id)
          source_id = node.source_id
          source    = source_id && HTM::Models::FileSource[source_id]

          success(node: { **node_detail(node), source_file: source&.file_path })
        end
      end
    end

    # Tool: Forget every node containing some text
    class ForgetContentTool < Tool
      destructive!
      description "Forget every memory whose content contains the given text (case-insensitive). " \
                  "Soft-deletes by default; permanent: true requires confirm: 'confirmed'."

      arguments do
        required(:content).filled(:string).description("Text to look for in memory content")
        optional(:permanent).filled(:bool).description("Delete permanently instead of soft-deleting (default: false)")
        optional(:confirm).filled(:string).description("Must be 'confirmed' when permanent is true")
      end

      def call(content:, permanent: false, confirm: nil)
        log_info "ForgetContentTool called: content=#{content.inspect}, permanent=#{permanent}"

        guarded do
          node_ids = session_htm.forget_content(content, soft: !permanent, confirm: htm_confirmation(confirm))

          success(content:, permanent:, count: node_ids.length, node_ids:)
        end
      end
    end

    # Tool: Permanently delete old soft-deleted nodes
    class PurgeDeletedTool < Tool
      destructive!
      description "Permanently delete memories that were soft-deleted before a cutoff. Requires confirm: 'confirmed'."

      arguments do
        optional(:older_than_days).filled(:integer).description("Purge nodes soft-deleted more than this many days ago (default: 30)")
        optional(:older_than).filled(:string).description("ISO8601 cutoff time; overrides older_than_days")
        required(:confirm).filled(:string).description("Must be 'confirmed'")
      end

      def call(confirm:, older_than_days: 30, older_than: nil)
        log_info "PurgeDeletedTool called: older_than=#{older_than.inspect}, older_than_days=#{older_than_days}"

        guarded do
          cutoff = older_than ? Time.parse(older_than) : Time.now - (older_than_days * 86_400)
          count  = session_htm.purge_deleted(older_than: cutoff, confirm: htm_confirmation(confirm))

          success(older_than: cutoff.iso8601, purged: count)
        end
      end
    end

    # Tool: List soft-deleted nodes
    class ListDeletedTool < Tool
      read_only!
      description "List soft-deleted memories (newest deletions first) so they can be restored or purged"

      arguments do
        optional(:limit).filled(:integer).description("Maximum number of nodes (default: 20)")
      end

      def call(limit: 20)
        log_info "ListDeletedTool called: limit=#{limit}"

        guarded do
          nodes = deleted_entries(limit:)

          success(count: nodes.length, nodes:)
        end
      end
    end

    # Tool: Clear the robot's working memory
    class ClearWorkingMemoryTool < Tool
      description "Clear the current robot's working memory. The memories stay in long-term memory."

      arguments do
      end

      def call
        htm = session_htm
        log_info "ClearWorkingMemoryTool called for robot=#{htm.robot_name}"

        guarded { success(**robot_identity(htm), cleared: htm.clear_working_memory) }
      end
    end

    # Tool: Assemble working memory into an LLM context string
    class AssembleContextTool < Tool
      read_only!
      description "Assemble the current robot's working memory into a single context string for an LLM prompt"

      STRATEGIES = %w[recent frequent balanced].freeze

      arguments do
        optional(:strategy).filled(:string).description(
          "'recent' (most recently used first), 'frequent' (most used first) or 'balanced' (frequency x recency, default)"
        )
        optional(:max_tokens).filled(:integer).description("Token budget for the context (default: the working memory size)")
      end

      def call(strategy: 'balanced', max_tokens: nil)
        log_info "AssembleContextTool called: strategy=#{strategy}, max_tokens=#{max_tokens.inspect}"

        guarded do
          raise ArgumentError, "strategy must be one of: #{STRATEGIES.join(', ')}" unless STRATEGIES.include?(strategy)

          working_memory = session_htm.working_memory
          options        = { strategy: strategy.to_sym, max_tokens: }.compact
          context        = working_memory.assemble_context(**options)

          success(strategy:, node_count: working_memory.node_count, token_count: HTM.count_tokens(context), context:)
        end
      end
    end

    # Tool: Add tags to a node
    class TagNodeTool < Tool
      description "Add tags to a memory node. Parent tags are created too (a:b:c also adds a and a:b)."

      arguments do
        required(:node_id).filled(:integer).description("The ID of the node")
        required(:tags).array(:string).description("Hierarchical tags to add (e.g., ['database:postgresql'])")
      end

      def call(node_id:, tags:)
        log_info "TagNodeTool called: node_id=#{node_id}, tags=#{tags.inspect}"

        guarded do
          HTM::InputValidator.tags!(tags)
          node = find_node!(node_id)
          node.add_tags(tags)
          session_htm.long_term_memory.clear_cache!

          success(node_id:, tags: node.tag_names.sort)
        end
      end
    end

    # Tool: Remove a tag from a node
    class UntagNodeTool < Tool
      description "Remove one tag from a memory node (its parent and child tags are left alone)"

      arguments do
        required(:node_id).filled(:integer).description("The ID of the node")
        required(:tag).filled(:string).description("The exact tag name to remove")
      end

      def call(node_id:, tag:)
        log_info "UntagNodeTool called: node_id=#{node_id}, tag=#{tag.inspect}"

        guarded do
          node = find_node!(node_id)
          tags = node.tag_names
          next failure("Node #{node_id} is not tagged '#{tag}'") unless tags.include?(tag)

          node.remove_tag(tag)
          session_htm.long_term_memory.clear_cache!

          success(node_id:, removed: tag, tags: (tags - [tag]).sort)
        end
      end
    end

    # Tool: Nodes related through the relationship graph
    class RelatedNodesTool < Tool
      read_only!
      description "Find memories related to a node through the relationship graph " \
                  "(edges weighted by embedding similarity or shared entities), strongest first"

      arguments do
        required(:node_id).filled(:integer).description("The ID of the node")
        optional(:limit).filled(:integer).description("Maximum number of related nodes (default: 10)")
        optional(:min_weight).filled(:float).description("Minimum edge weight 0.0-1.0 (default: 0.0)")
      end

      def call(node_id:, limit: 10, min_weight: 0.0)
        log_info "RelatedNodesTool called: node_id=#{node_id}, limit=#{limit}, min_weight=#{min_weight}"

        guarded do
          find_node!(node_id)
          related = related_entries(node_id, limit:, min_weight:)

          success(node_id:, count: related.length, related:)
        end
      end
    end

    # Tool: How a memory changed over time
    class TimelineTool < Tool
      read_only!
      description "Show the history of a memory: every state it went through (including superseded, merged and " \
                  "archived ones that recall leaves out) and each change between them (removed, restored, changed) " \
                  "with its reason, oldest first. Give a node_id, a query whose top matches seed the histories, or an " \
                  "entity for the one history of everything memory says about it."

      arguments do
        optional(:query).filled(:string).description("What the memory is about (searched with strategy)")
        optional(:node_id).filled(:integer).description("Any node in the history, retired or not")
        optional(:entity).filled(:string).description(
          "An entity (name, alias or id) instead of a query or node_id: the history of the memories mentioning it"
        )
        optional(:entity_type).filled(:string).description("The entity's type, for a name that entities of several types share")
        optional(:strategy).filled(:string).description("Search strategy for query: 'vector', 'fulltext' (default) or 'hybrid'")
        optional(:limit).filled(:integer).description("Matches to seed histories from (default: 5)")
        optional(:max_depth).filled(:integer).description("Links to follow at most (default: 25)")
      end

      def call(query: nil, node_id: nil, entity: nil, entity_type: nil, strategy: 'fulltext', limit: 5, max_depth: HTM::Timeline::MAX_DEPTH)
        log_info "TimelineTool called: query=#{query.inspect}, node_id=#{node_id.inspect}, entity=#{entity.inspect}"
        return failure("Give a query, a node_id or an entity") unless query || node_id || entity

        guarded do
          subject   = node_id || query
          about     = entity && entity_named(entity, entity_type, argument: 'entity_type')
          histories = timeline_view(session_htm.timeline(subject, entity: about, strategy: strategy.to_sym, limit:, max_depth:))

          success(subject:, entity: about && entity_brief(about), count: histories.length, histories:)
        end
      end
    end

    # Tool: Confirm a memory
    class ConfirmTool < Tool
      description "Confirm a memory: upgrade an inferred memory or hypothesis (or an extracted fact) to asserted " \
                  "on the strength of evidence memories. Each is linked as confirming it, keeping its prior status."

      arguments do
        required(:node_id).filled(:integer).description("The memory to confirm")
        required(:evidence).array(:integer).description("IDs of the memories that confirm it (at least one)")
        optional(:reason).filled(:string).description("Why the evidence settles it")
        optional(:confidence).filled(:float).description("Its new confidence, 0.0-1.0")
      end

      def call(node_id:, evidence:, reason: nil, confidence: nil)
        log_info "ConfirmTool called: node_id=#{node_id}, evidence=#{evidence.inspect}"

        guarded { success(**session_htm.confirm(node_id, evidence:, reason:, confidence:)) }
      end
    end

    # Tool: When was something first mentioned?
    class FirstMentionTool < Tool
      read_only!
      description "Find when something was first mentioned and whether memory can establish it. Direct evidence " \
                  "is a memory stated or extracted from a source with a known event time; inferred memories, " \
                  "hypotheses and dates read from text are indirect. established is false when indirect evidence " \
                  "points earlier than the earliest direct match; those matches are listed in earlier_indirect. " \
                  "When the query is the name or alias of a known entity, entity names it and the answer " \
                  "covers every memory mentioning it, under any of its names."

      arguments do
        required(:query).filled(:string).description("What was mentioned")
        optional(:strategy).filled(:string).description("Search strategy: 'vector', 'fulltext' (default) or 'hybrid'")
        optional(:limit).filled(:integer).description("Matches to judge (default: 50)")
        optional(:timeframe).filled(:string).description("Only memories from this time (as for recall)")
      end

      def call(query:, strategy: 'fulltext', limit: 50, timeframe: nil)
        log_info "FirstMentionTool called: query=#{query.inspect}, strategy=#{strategy}"

        guarded do
          answer = session_htm.first_mention(query, strategy: strategy.to_sym, limit:,
                                                    timeframe: timeframe_input(timeframe))
          success(**first_mention_view(answer))
        end
      end
    end

    # Tool: Extract atomic propositions from text
    class ExtractPropositionsTool < Tool
      description "Break text into atomic, self-contained factual propositions using the configured LLM. " \
                  "With remember: true each proposition is stored as its own memory."

      arguments do
        required(:text).filled(:string).description("The text to decompose")
        optional(:remember).filled(:bool).description("Store each proposition as a memory node (default: false)")
      end

      def call(text:, remember: false)
        log_info "ExtractPropositionsTool called: text=#{text[0..50].inspect}..., remember=#{remember}"

        guarded do
          propositions = HTM.extract_propositions(text)
          node_ids     = remember == true ? propositions.map { store(it) } : []

          success(count: propositions.length, propositions:, node_ids:)
        end
      end

      private

      def store(proposition) = session_htm.remember(proposition, status: :extracted)
    end

    # Tool: List the robots sharing memory
    class ListRobotsTool < Tool
      read_only!
      description "List the robots that share HTM's memory (the hive mind), most recently active first"

      arguments do
        optional(:limit).filled(:integer).description("Maximum number of robots (default: 50)")
      end

      def call(limit: 50)
        log_info "ListRobotsTool called: limit=#{limit}"

        guarded do
          robots = robot_entries(limit:)

          success(current_robot: session_htm.robot_name, count: robots.length, robots:)
        end
      end
    end

    # Node, working memory, proposition and robot tools for registration
    NODE_TOOLS = [
      GetNodeTool,
      ForgetContentTool,
      PurgeDeletedTool,
      ListDeletedTool,
      ClearWorkingMemoryTool,
      AssembleContextTool,
      TagNodeTool,
      UntagNodeTool,
      RelatedNodesTool,
      TimelineTool,
      ConfirmTool,
      FirstMentionTool,
      ExtractPropositionsTool,
      ListRobotsTool
    ].freeze
  end
end
