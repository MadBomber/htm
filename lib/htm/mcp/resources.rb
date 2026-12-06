# frozen_string_literal: true

require 'fast_mcp'
require_relative 'tool_support'
require_relative '../admin'

class HTM
  module MCP
    # Resource: Robot Groups
    class RobotGroupsResource < FastMcp::Resource
      include ToolSupport

      uri "htm://groups"
      resource_name "HTM Robot Groups"
      mime_type "application/json"

      def content
        groups = GroupSession.group_names.map { find_group(it).status }

        { count: groups.length, groups: }.to_json
      end
    end

    # Resource: Memory Statistics
    class MemoryStatsResource < FastMcp::Resource
      include ToolSupport

      uri "htm://statistics"
      resource_name "HTM Memory Statistics"
      mime_type "application/json"

      def content
        { **record_counts, **robot_fields(session_htm), **embedding_fields(HTM.configuration) }.to_json
      end

      private

      def record_counts
        {
          total_nodes:    HTM::Models::Node.count,
          total_tags:     HTM::Models::Tag.count,
          total_entities: HTM::Models::Entity.canonical.count,
          total_robots:   HTM::Models::Robot.count
        }
      end

      def robot_fields(htm)
        {
          current_robot:     htm.robot_name,
          robot_id:          htm.robot_id,
          robot_initialized: Session.robot_initialized?
        }
      end

      def embedding_fields(config)
        { embedding_provider: config.embedding_provider, embedding_model: config.embedding_model }
      end
    end

    # Resource: Tag Hierarchy
    class TagHierarchyResource < FastMcp::Resource
      uri "htm://tags/hierarchy"
      resource_name "HTM Tag Hierarchy"
      mime_type "text/plain"

      # The tree of every tag, or of the tags in the given dataset
      def initialize(params = {}, tags: HTM::Models::Tag.dataset)
        super(params)
        @tags = tags
      end

      def content
        HTM::Models::Tag.tree_string(@tags)
      end
    end

    # Resource: Recent Memories
    class RecentMemoriesResource < FastMcp::Resource
      include ToolSupport

      uri           "htm://memories/recent"
      resource_name "Recent HTM Memories"
      mime_type     "application/json"

      def content
        recent = HTM::Models::Node.eager(:tags)
                                  .order(Sequel.desc(:created_at))
                                  .limit(20)
                                  .all

        { recent_memories: node_summaries(recent, content_limit: 200) }.to_json
      end
    end

    # Resource: Active configuration (no credentials)
    class ConfigResource < FastMcp::Resource
      uri           "htm://config"
      resource_name "HTM Configuration"
      mime_type     "application/json"

      def content
        config = HTM.configuration
        {
          environment:          config.environment,
          embedding:            { provider: config.embedding_provider, model: config.embedding_model,
                                  dimensions: config.embedding_dimensions },
          tag:                  { provider: config.tag_provider, model: config.tag_model },
          proposition:          { provider: config.proposition_provider, model: config.proposition_model,
                                  enabled: config.extract_propositions },
          entity:               entity_settings(config),
          chunking:             { chunk_size: config.chunk_size, chunk_overlap: config.chunk_overlap },
          job_backend:          config.job_backend,
          week_start:           config.week_start,
          robots:               HTM::Robots.settings.slice(:provider, :model, :teams, :batch_size, :idle_seconds)
        }.to_json
      end

      private

      def entity_settings(config)
        { provider: config.entity_provider, model: config.entity_model, enabled: config.extract_entities,
          types: config.entity_types, resolution: config.entity_resolution }
      end
    end

    # Resource: Loaded files
    class FileSourcesResource < FastMcp::Resource
      uri           "htm://files"
      resource_name "HTM Loaded Files"
      mime_type     "application/json"

      def content
        files = HTM::Models::FileSource.order(:file_path).all.map do |source|
          { file_path: source.file_path, chunk_count: source.chunks_dataset.count,
            sync_state: HTM::Admin::FileCommands.sync_state(source).to_s,
            last_synced_at: source.last_synced_at&.iso8601 }
        end

        { count: files.length, totals: HTM::Admin::FileCommands.file_totals, files: }.to_json
      end
    end

    # Resource: The entities memory mentions most
    class EntitiesResource < FastMcp::Resource
      include ToolSupport

      # Entities listed
      LIMIT = 50

      uri           "htm://entities"
      resource_name "HTM Entities"
      description   "The people, organizations, locations, products and events memory mentions most"
      mime_type     "application/json"

      def content
        entities = entities_view(session_htm.entities(limit: LIMIT))

        { count: entities.length, entities: }.to_json
      end
    end

    # Resource: Startup prompt telling the robot how to use its long-term memory
    class StartupPromptResource < FastMcp::Resource
      uri           "htm://prompts/startup"
      resource_name "HTM Startup Prompt"
      description   "System prompt for a robot that uses HTM as its long-term memory"
      mime_type     "text/plain"

      # @param session [#robot_name, #robot_initialized?] The MCP session
      def initialize(params = {}, session: Session)
        super(params)
        @session = session
      end

      def content
        HTM::StartupPrompt.render(robot_name: (@session.robot_name if @session.robot_initialized?), channel: :mcp)
      end
    end

    # All resources for registration
    RESOURCES = [
      StartupPromptResource,
      MemoryStatsResource,
      TagHierarchyResource,
      RecentMemoriesResource,
      RobotGroupsResource,
      ConfigResource,
      FileSourcesResource,
      EntitiesResource
    ].freeze
  end
end
