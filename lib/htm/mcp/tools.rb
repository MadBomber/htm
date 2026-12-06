# frozen_string_literal: true

require_relative 'tool'

class HTM
  module MCP
    # Session state for the current robot
    # Each MCP client spawns its own server process, so this is naturally isolated
    module Session
      DEFAULT_ROBOT_NAME = "mcp_default"

      class << self
        attr_reader :logger

        # Use the given logger for all MCP session logging
        def attach_logger(logger)
          @logger = logger
        end

        def htm_instance
          @htm_instance ||= build(DEFAULT_ROBOT_NAME)
        end

        def set_robot(name)
          @robot_name   = name
          @htm_instance = build(name)
          logger&.info "Robot set: #{name} (id=#{@htm_instance.robot_id})"
          @htm_instance
        end

        def robot_name
          @robot_name || DEFAULT_ROBOT_NAME
        end

        def robot_initialized?
          @robot_name != nil
        end

        private

        # An HTM instance for the robot, its working memory refilled from the
        # database so context survives a server restart
        def build(name)
          HTM.new(robot_name: name).tap { it.working_memory.restore(it.robot_id) }
        end
      end
    end

    # Tool: Set the robot identity for this session
    class SetRobotTool < Tool
      description "Set the robot identity for this session. Call this first to establish your robot name. " \
                  "The robot's working memory from earlier sessions is restored."

      arguments do
        required(:name).filled(:string).description("The robot name (will be created if it doesn't exist)")
      end

      def call(name:)
        log_info "SetRobotTool called: name=#{name.inspect}"

        htm = Session.set_robot(name)

        {
          success:              true,
          **robot_identity(htm),
          node_count:           robot_record(htm).node_count,
          working_memory_nodes: htm.working_memory.node_count,
          message:              "Robot '#{name}' is now active for this session"
        }.to_json
      end
    end

    # Tool: Get current robot info
    class GetRobotTool < Tool
      read_only!
      description "Get information about the current robot for this session"

      arguments do
      end

      def call
        log_info "GetRobotTool called"

        htm = session_htm

        {
          success:        true,
          **robot_identity(htm),
          initialized:    Session.robot_initialized?,
          memory_summary: robot_record(htm).memory_summary
        }.to_json
      end
    end

    # Tool: Get working memory contents for session restore
    class GetWorkingMemoryTool < Tool
      read_only!
      description "Get all working memory contents for the current robot. Use this to restore a previous session."

      arguments do
      end

      def call
        htm = session_htm
        log_info "GetWorkingMemoryTool called for robot=#{htm.robot_name}"

        nodes = working_memory_entries(robot_record(htm))
        count = nodes.length

        log_info "GetWorkingMemoryTool complete: #{count} nodes in working memory"
        { success: true, **robot_identity(htm), count:, working_memory: nodes }.to_json
      rescue StandardError => e
        log_error "GetWorkingMemoryTool error: #{e.message}"
        { success: false, error: e.message, count: 0, working_memory: [] }.to_json
      end
    end

    # Tool: Remember information
    class RememberTool < Tool
      OCCURRED_AT = "When it happened (ISO8601 or 'yesterday'). Leave it out when the content says when ('last Friday', " \
                    "'March 3, 2025'): HTM reads that against today's date, else uses now"
      SUPERSEDES  = "IDs of memories this one replaces. They are retired (soft-deleted, validity ended) in the same " \
                    "transaction and stay in this memory's timeline"
      ENTITIES    = "Entities (people, organizations, locations, products, events) the content is about. They are " \
                    "linked at once; entities found by extraction, when enabled, are added in the background"
      SURFACE     = "The entity as the content writes it, when not by its name (e.g., 'Dr. Chen')"

      description "Store information in HTM long-term memory with optional tags, metadata and entities. " \
                  "Embeddings, tags (and propositions and entities, when enabled) are added in the background."

      arguments do
        required(:content).filled(:string).description("The content to remember")
        optional(:tags).array(:string).description("Optional lowercase tags, levels split by colons (e.g., ['database:postgresql'])")
        optional(:metadata).hash.description("Optional metadata key-value pairs")
        optional(:entities).array(:hash) do
          required(:name).filled(:string).description("The entity's name (e.g., 'Alice Chen')")
          required(:type).filled(:string).description("Its type: one of the configured types (e.g., 'person', 'organization')")
          optional(:surface_text).filled(:string).description(SURFACE)
        end.description(ENTITIES)
        optional(:occurred_at).filled(:string).description(OCCURRED_AT)
        optional(:occurred_until).filled(:string).description("When it stopped happening, for an event span")
        optional(:valid_from).filled(:string).description("When the stated state became true (default: occurred_at)")
        optional(:valid_until).filled(:string).description("When the stated state stopped being true")
        optional(:supersedes).array(:integer).description(SUPERSEDES)
        optional(:reason).filled(:string).description("Why the superseded memories are wrong now")
        optional(:transition).filled(:string).description("Kind of change: 'removed', 'restored' or 'changed'")
        optional(:status).filled(:string).description(
          "How it is known: 'asserted' (default; stated directly), 'extracted' (copied from a source), " \
          "'inferred' (concluded from other memories) or 'hypothesis' (unconfirmed)"
        )
        optional(:confidence).filled(:float).description("Confidence in it, 0.0-1.0 (default: unrated)")
        optional(:evidence).array(:integer).description(
          "IDs of memories it rests on (give them for inferred memories and hypotheses)"
        )
      end

      def call(content:, tags: [], metadata: {}, entities: [], supersedes: [], status: 'asserted', confidence: nil,
               evidence: [], **event_time)
        log_info "RememberTool called: content=#{content[0..50].inspect}..."

        guarded do
          htm     = session_htm
          node_id = htm.remember(content, tags:, metadata:, entities:, supersedes:, status:, confidence:, evidence:,
                                          **event_time)
          stored  = stored_view(HTM::Models::Node.eager(:tags).first!(id: node_id))

          log_info "Memory stored: node_id=#{node_id}, robot=#{htm.robot_name}, tags=#{stored[:tags]}"

          { success: true, node_id:, **robot_identity(htm), superseded: supersedes, **stored }.to_json
        end
      end

      private

      # What remember reports about the node it stored
      def stored_view(node)
        {
          content:     node.content,
          **knowledge(node).except(:conflicts),
          tags:        tag_names(node),
          entities:    entities_of(node.id),
          occurred_at: node.occurred_at&.iso8601,
          time_source: node.time_source,
          created_at:  node.created_at.iso8601
        }
      end
    end

    # Tool: Recall memories
    class RecallTool < Tool
      STATUS_FILTER = "Only memories known these ways: any of 'asserted', 'extracted', 'inferred', 'hypothesis' " \
                      "(['asserted', 'extracted'] keeps direct evidence only). Each result carries its " \
                      'epistemic_status, confidence, evidence and conflicts'
      ENTITY_FILTER = "Only memories mentioning this entity: its name, one of its aliases, or its id. " \
                      'Each result carries the entities it mentions'
      TYPE_FILTER   = "Only memories mentioning an entity of this type, or of one of several separated by commas " \
                      "(e.g., 'person' or 'person,organization')"
      TIMEFRAME     = "Time filter: natural language ('today', 'yesterday', 'last week', 'few days ago', 'last month'), " \
                      "'auto' to extract it from the query, an ISO8601 date (that day), or a range 'start..end' " \
                      '(through the end day)'

      read_only!
      description "Search and retrieve memories from HTM using semantic (vector), full-text, or hybrid search, " \
                  "optionally filtered by time, metadata and the entities they mention. Found memories join " \
                  "the robot's working memory."

      arguments do
        required(:query).filled(:string).description("Search query - can be natural language or keywords")
        optional(:limit).filled(:integer).description("Maximum number of results (default: 10)")
        optional(:strategy).filled(:string).description("Search strategy: 'vector', 'fulltext', or 'hybrid' (default: 'hybrid')")
        optional(:timeframe).filled(:string).description(TIMEFRAME)
        optional(:metadata).hash.description("Only memories whose metadata contains these key-value pairs")
        optional(:time_axis).filled(:string).description(
          "What timeframe filters on: 'event' (default; when the memory happened, any overlap with its span) " \
          "or 'recorded' (when HTM stored it)"
        )
        optional(:as_of).filled(:string).description("Only memories whose state was true at this moment (ISO8601 or natural language)")
        optional(:query_tags).array(:string).description("Tags that boost relevance (used with with_relevance)")
        optional(:with_relevance).filled(:bool).description(
          "Rank by a composite relevance score (semantic, tag, recency, access) and return it (default: false)"
        )
        optional(:include_history).filled(:bool).description(
          "Follow each result with the earlier states it replaced (superseded, merged or archived), each with " \
          "a status and a history_note saying what changed and when (default: false)"
        )
        optional(:status).array(:string).description(STATUS_FILTER)
        optional(:min_confidence).filled(:float).description("Only memories at least this confident, 0.0-1.0 (unrated = 1.0)")
        optional(:entity).filled(:string).description(ENTITY_FILTER)
        optional(:entities).array(:string).description("Only memories mentioning these entities (names, aliases or ids)")
        optional(:entity_match).filled(:string).description("'any' (at least one of the entities, default) or 'all' (every one)")
        optional(:entity_type).filled(:string).description(TYPE_FILTER)
      end

      def call(query:, limit: 10, strategy: 'hybrid', **filters)
        htm        = session_htm
        robot_name = htm.robot_name
        log_info "RecallTool called: query=#{query.inspect}, strategy=#{strategy}, limit=#{limit}, robot=#{robot_name}"

        guarded do
          entity_type!(filters[:entity_type])
          results = recall_results(htm, query, "Recall", limit:, strategy:, **filters)

          { success: true, query:, strategy:, robot_name:, count: results.length, results: }.to_json
        end
      end
    end

    # Tool: Forget a memory
    class ForgetTool < Tool
      destructive!
      description "Forget a memory. Soft-deletes by default (recoverable with restore); " \
                  "permanent: true deletes it for good and requires confirm: 'confirmed'."

      arguments do
        required(:node_id).filled(:integer).description("The ID of the node to forget")
        optional(:permanent).filled(:bool).description("Delete permanently instead of soft-deleting (default: false)")
        optional(:confirm).filled(:string).description("Must be 'confirmed' when permanent is true")
      end

      def call(node_id:, permanent: false, confirm: nil)
        htm        = session_htm
        robot_name = htm.robot_name
        log_info "ForgetTool called: node_id=#{node_id}, permanent=#{permanent}, robot=#{robot_name}"

        guarded do
          htm.forget(node_id, soft: !permanent, confirm: htm_confirmation(confirm))

          log_info "Memory #{permanent ? 'permanently deleted' : 'soft-deleted'}: node_id=#{node_id}"

          message = permanent ? "Memory permanently deleted." : "Memory soft-deleted. Use restore to recover."
          { success: true, node_id:, robot_name:, permanent:, message: }.to_json
        end
      end
    end

    # Tool: Restore a forgotten memory
    class RestoreTool < Tool
      description "Restore a soft-deleted memory"

      arguments do
        required(:node_id).filled(:integer).description("The ID of the node to restore")
      end

      def call(node_id:)
        htm        = session_htm
        robot_name = htm.robot_name
        log_info "RestoreTool called: node_id=#{node_id}, robot=#{robot_name}"

        guarded do
          htm.restore(node_id)

          log_info "Memory restored: node_id=#{node_id}"

          { success: true, node_id:, robot_name:, message: "Memory restored successfully" }.to_json
        end
      end
    end

    # Tool: List tags
    class ListTagsTool < Tool
      read_only!
      description "List all tags in HTM, optionally filtered by prefix"

      arguments do
        optional(:prefix).filled(:string).description("Filter tags by prefix (e.g., 'database' returns 'database:postgresql', etc.)")
      end

      def call(prefix: nil)
        log_info "ListTagsTool called: prefix=#{prefix.inspect}"

        tags  = tags_dataset(prefix).map { { name: it.name, node_count: it.nodes.count } }
        count = tags.length

        log_info "ListTagsTool complete: found #{count} tags"

        { success: true, prefix:, count:, tags: }.to_json
      end

      private

      # All tags ordered by name, narrowed to a prefix when one is given
      def tags_dataset(prefix)
        dataset = HTM::Models::Tag.order(:name)
        prefix ? dataset.with_prefix(prefix) : dataset
      end
    end

    # Tool: Search tags with fuzzy matching
    class SearchTagsTool < Tool
      read_only!
      description "Search for tags using fuzzy matching (typo-tolerant). Use this when you're unsure of exact tag names."

      arguments do
        required(:query).filled(:string).description("Search query - can contain typos (e.g., 'postgrsql' finds 'database:postgresql')")
        optional(:limit).filled(:integer).description("Maximum number of results (default: 20)")
        optional(:min_similarity).filled(:float).description("Minimum similarity threshold 0.0-1.0 (default: 0.3, lower = more fuzzy)")
      end

      def call(query:, limit: 20, min_similarity: 0.3)
        log_info "SearchTagsTool called: query=#{query.inspect}, limit=#{limit}, min_similarity=#{min_similarity}"

        results = session_htm.long_term_memory.search_tags(query, limit:, min_similarity:)
        tags    = results.map { tag_match(it) }
        count   = tags.length

        log_info "SearchTagsTool complete: found #{count} tags"

        { success: true, query:, min_similarity:, count:, tags: }.to_json
      end

      private

      # A search_tags row enriched with the tag's node count
      def tag_match(result)
        name = result[:name]
        tag  = HTM::Models::Tag.first(name:)
        {
          name:,
          similarity: result[:similarity].round(3),
          node_count: tag&.nodes&.count || 0
        }
      end
    end

    # Tool: Find nodes by topic with fuzzy option
    class FindByTopicTool < Tool
      read_only!
      description "Find memory nodes by topic/tag with optional fuzzy matching for typo tolerance"

      arguments do
        required(:topic).filled(:string).description("Topic or tag to search for (e.g., 'database:postgresql' or 'postgrsql' with fuzzy)")
        optional(:fuzzy).filled(:bool).description("Enable fuzzy matching for typo tolerance (default: false)")
        optional(:exact).filled(:bool).description("Require exact tag match (default: false, uses prefix matching)")
        optional(:limit).filled(:integer).description("Maximum number of results (default: 20)")
        optional(:min_similarity).filled(:float).description("Minimum similarity for fuzzy mode (default: 0.3)")
      end

      # fuzzy and exact are optional flags; an omitted flag means false
      def call(topic:, fuzzy: nil, exact: nil, limit: 20, min_similarity: 0.3)
        flags = { fuzzy: fuzzy == true, exact: exact == true }
        log_info "FindByTopicTool called: topic=#{topic.inspect}, fuzzy=#{flags[:fuzzy]}, exact=#{flags[:exact]}"

        nodes   = session_htm.long_term_memory.nodes_by_topic(topic, **flags, min_similarity:, limit:)
        results = topic_results(nodes.map { it['id'] })
        count   = results.length

        log_info "FindByTopicTool complete: found #{count} nodes"

        { success: true, topic:, **flags, count:, results: }.to_json
      end

      private

      # The nodes with these ids as truncated node summaries, in the order given; nodes that are gone are left out
      def topic_results(ids)
        return [] if ids.empty?

        nodes = HTM::Models::Node.where(id: ids).eager(:tags).all.to_h { [it.id, it] }
        node_summaries(nodes.values_at(*ids).compact, content_limit: 200)
      end
    end

    # Tool: Get memory statistics
    class StatsTool < Tool
      read_only!
      description "Get statistics about HTM memory: nodes, enrichment coverage (embeddings, tags, propositions), " \
                  "tags, robots, loaded files, relationships, and this session's working memory"

      arguments do
      end

      def call
        htm = session_htm
        log_info "StatsTool called for robot=#{htm.robot_name}"

        robot      = current_robot(htm)
        statistics = memory_statistics

        log_info "StatsTool complete: #{statistics.dig(:nodes, :active)} active nodes, #{statistics.dig(:tags, :total)} tags"

        { success: true, current_robot: robot, statistics: }.to_json
      rescue StandardError => e
        log_error "StatsTool error: #{e.message}"
        failure(e.message)
      end

      private

      def current_robot(htm)
        id             = htm.robot_id
        working_memory = htm.working_memory
        {
          name:           htm.robot_name,
          id:,
          memory_summary: HTM::Models::Robot[id].memory_summary,
          working_memory: {
            nodes:       working_memory.node_count,
            tokens:      working_memory.token_count,
            max_tokens:  working_memory.max_tokens,
            utilization: working_memory.utilization_percentage
          }
        }
      end
    end

    # All individual tools for registration
    TOOLS = [
      SetRobotTool,
      GetRobotTool,
      GetWorkingMemoryTool,
      RememberTool,
      RecallTool,
      ForgetTool,
      RestoreTool,
      ListTagsTool,
      SearchTagsTool,
      FindByTopicTool,
      StatsTool
    ].freeze
  end
end
