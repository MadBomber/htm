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
          HTM.new(robot_name: name).tap { restore_working_memory(it) }
        end

        # Loads the nodes the database marks as in the robot's working memory,
        # oldest first, while they fit the token budget
        def restore_working_memory(htm)
          working_memory = htm.working_memory
          HTM::Models::RobotNode.where(robot_id: htm.robot_id).in_working_memory
                                .eager(:node).order(:last_remembered_at).all
                                .filter_map(&:node).each do |node|
            tokens = node.token_count.to_i
            next unless working_memory.has_space?(tokens)

            working_memory.add_from_sync(id: node.id, content: node.content, token_count: tokens,
                                         created_at: node.created_at)
          end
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

      private

      # The robot's working memory entries, most recently remembered first
      def working_memory_entries(robot)
        robot.robot_nodes_dataset
             .in_working_memory
             .eager(node: :tags)
             .order(Sequel.desc(:last_remembered_at))
             .all
             .filter_map { format_working_memory_entry(it) }
      end

      def format_working_memory_entry(robot_node)
        node = robot_node.node
        return nil unless node

        {
          id:                 node.id,
          content:            node.content,
          tags:               node.tags.map(&:name),
          remember_count:     robot_node.remember_count,
          last_remembered_at: robot_node.last_remembered_at&.iso8601,
          created_at:         node.created_at.iso8601
        }
      end
    end

    # Tool: Remember information
    class RememberTool < Tool
      description "Store information in HTM long-term memory with optional tags and metadata. " \
                  "Embeddings, tags (and propositions, when enabled) are added in the background."

      arguments do
        required(:content).filled(:string).description("The content to remember")
        optional(:tags).array(:string).description("Optional tags for categorization (e.g., ['database:postgresql', 'config'])")
        optional(:metadata).hash.description("Optional metadata key-value pairs")
      end

      def call(content:, tags: [], metadata: {})
        log_info "RememberTool called: content=#{content[0..50].inspect}..."

        guarded do
          htm     = session_htm
          node_id = htm.remember(content, tags:, metadata:)
          node    = HTM::Models::Node.eager(:tags).first!(id: node_id)
          names   = tag_names(node)

          log_info "Memory stored: node_id=#{node_id}, robot=#{htm.robot_name}, tags=#{names}"

          {
            success:    true,
            node_id:,
            **robot_identity(htm),
            content:    node.content,
            tags:       names,
            created_at: node.created_at.iso8601
          }.to_json
        end
      end
    end

    # Tool: Recall memories
    class RecallTool < Tool
      read_only!
      description "Search and retrieve memories from HTM using semantic (vector), full-text, or hybrid search, " \
                  "optionally filtered by time and metadata. Found memories join the robot's working memory."

      arguments do
        required(:query).filled(:string).description("Search query - can be natural language or keywords")
        optional(:limit).filled(:integer).description("Maximum number of results (default: 10)")
        optional(:strategy).filled(:string).description("Search strategy: 'vector', 'fulltext', or 'hybrid' (default: 'hybrid')")
        optional(:timeframe).filled(:string).description(
          "Time filter: natural language ('today', 'yesterday', 'last week', 'few days ago', 'last month'), " \
          "'auto' to extract it from the query, an ISO8601 range 'start..end', or an ISO8601 date (since then)"
        )
        optional(:metadata).hash.description("Only memories whose metadata contains these key-value pairs")
        optional(:query_tags).array(:string).description("Tags that boost relevance (used with with_relevance)")
        optional(:with_relevance).filled(:bool).description(
          "Rank by a composite relevance score (semantic, tag, recency, access) and return it (default: false)"
        )
      end

      def call(query:, limit: 10, strategy: 'hybrid', **)
        htm        = session_htm
        robot_name = htm.robot_name
        log_info "RecallTool called: query=#{query.inspect}, strategy=#{strategy}, limit=#{limit}, robot=#{robot_name}"

        guarded do
          rows    = htm.recall(query, **recall_options(limit:, strategy:, **))
          results = recall_entries(rows)
          count   = results.length

          log_info "Recall complete: found #{count} memories"

          { success: true, query:, strategy:, robot_name:, count:, results: }.to_json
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
        results = nodes.filter_map { topic_result(it) }
        count   = results.length

        log_info "FindByTopicTool complete: found #{count} nodes"

        { success: true, topic:, **flags, count:, results: }.to_json
      end

      private

      # A nodes_by_topic row as a truncated node summary, or nil when the node is gone
      def topic_result(node_attrs)
        node = node_with_tags(node_attrs['id'])
        node && node_summary(node, content_limit: 200)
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

      # Node, tag, robot, file and relationship counts across all of memory
      # NOTE: Node uses set_dataset to exclude deleted, so .count returns active nodes
      def memory_statistics
        nodes  = HTM::Models::Node
        active = nodes.count
        with_embeddings = nodes.with_embeddings.count
        with_tags       = nodes.with_tags.count
        {
          nodes:         {
            active:,
            deleted:            nodes.deleted.count,
            with_embeddings:,
            without_embeddings: active - with_embeddings,
            with_tags:,
            without_tags:       active - with_tags,
            propositions:       nodes.propositions.count
          },
          tags:          { total: HTM::Models::Tag.count },
          robots:        { total: HTM::Models::Robot.count },
          files:         { total: HTM::Models::FileSource.count, chunks: nodes.exclude(source_id: nil).count },
          relationships: { total: HTM::Models::NodeRelationship.count }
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
