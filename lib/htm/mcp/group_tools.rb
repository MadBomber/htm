# frozen_string_literal: true

require_relative 'tool'

class HTM
  module MCP
    # Session state for robot groups
    module GroupSession
      class << self
        def groups
          @groups ||= {}
        end

        def get_group(name)
          groups[name]
        end

        def set_group(name, group)
          groups[name] = group
        end

        def remove_group(name)
          group = groups.delete(name)
          group&.shutdown
        end

        def group_names
          groups.keys
        end
      end
    end

    # Tool: Create a new robot group
    class CreateGroupTool < Tool
      description "Create a new robot group for coordinating multiple robots with shared working memory"

      arguments do
        required(:name).filled(:string).description("Unique name for the robot group")
        optional(:max_tokens).filled(:integer).description("Maximum token budget for shared working memory (default: 4000)")
        optional(:join_as).filled(:string).description("Role to join as: 'active' or 'passive' (default: 'active')")
      end

      def call(name:, max_tokens: 4000, join_as: 'active')
        log_info "CreateGroupTool called: name=#{name.inspect}, max_tokens=#{max_tokens}"

        return failure("Group '#{name}' already exists in this session") if find_group(name)

        # Create the group with the current robot as initial member
        robot_name = Session.robot_name
        group      = HTM::RobotGroup.new(name:, **initial_members(robot_name, join_as), max_tokens:)
        GroupSession.set_group(name, group)

        log_info "Group created: #{name}, robot=#{robot_name} joined as #{join_as}"

        {
          success:      true,
          group_name:   name,
          max_tokens:,
          robot_name:,
          role:         join_as,
          message:      "Group '#{name}' created. Robot '#{robot_name}' joined as #{join_as}."
        }.to_json
      rescue StandardError => e
        log_error "CreateGroupTool error: #{e.message}"
        failure(e.message)
      end

      private

      # Active and passive member lists with the robot under its role;
      # an unknown role leaves both lists empty
      def initial_members(robot_name, role)
        members = { active: [], passive: [] }
        key     = role.to_sym
        members[key] = [robot_name] if members.key?(key)
        members
      end
    end

    # Tool: List all robot groups
    class ListGroupsTool < Tool
      read_only!
      description "List all robot groups in this session with their status"

      arguments do
      end

      def call
        log_info "ListGroupsTool called"

        groups = GroupSession.group_names.map { group_entry(it) }
        count  = groups.length

        log_info "ListGroupsTool complete: #{count} groups"

        { success: true, count:, groups: }.to_json
      end

      private

      # Summary of the named group's status
      def group_entry(name)
        status = GroupSession.get_group(name).status
        {
          name:,
          active_robots:  status[:active],
          passive_robots: status[:passive],
          **status.slice(:total_members, :in_sync, :token_utilization)
        }
      end
    end

    # Tool: Get detailed group status
    class GetGroupStatusTool < Tool
      read_only!
      description "Get detailed status of a specific robot group"

      arguments do
        required(:name).filled(:string).description("Name of the robot group")
      end

      def call(name:)
        log_info "GetGroupStatusTool called: name=#{name.inspect}"

        with_group(name) do |group|
          status     = group.status
          sync_stats = group.sync_stats

          log_info "GetGroupStatusTool complete: #{name}"

          { success: true, group_name: name, status:, sync_stats: }.to_json
        end
      end
    end

    # Tool: Join current robot to an existing group
    class JoinGroupTool < Tool
      description "Join the current robot to an existing robot group"

      arguments do
        required(:name).filled(:string).description("Name of the robot group to join")
        optional(:role).filled(:string).description("Role to join as: 'active' or 'passive' (default: 'active')")
      end

      def call(name:, role: 'active')
        log_info "JoinGroupTool called: name=#{name.inspect}, role=#{role}"

        with_group(name) do |group|
          robot_name = Session.robot_name
          next failure("Robot '#{robot_name}' is already a member of group '#{name}'") if group.member?(robot_name)

          robot_id = role == 'passive' ? group.add_passive(robot_name) : group.add_active(robot_name)

          log_info "Robot #{robot_name} joined group #{name} as #{role}"

          {
            success:    true,
            group_name: name,
            robot_name:,
            robot_id:,
            role:,
            message:    "Robot '#{robot_name}' joined group '#{name}' as #{role}"
          }.to_json
        end
      rescue ArgumentError => e
        failure(e.message)
      end
    end

    # Tool: Leave a robot group
    class LeaveGroupTool < Tool
      description "Remove the current robot from a robot group"

      arguments do
        required(:name).filled(:string).description("Name of the robot group to leave")
      end

      def call(name:)
        log_info "LeaveGroupTool called: name=#{name.inspect}"

        with_group(name) do |group|
          robot_name = Session.robot_name
          next failure("Robot '#{robot_name}' is not a member of group '#{name}'") unless group.member?(robot_name)

          group.remove(robot_name)

          log_info "Robot #{robot_name} left group #{name}"

          {
            success:    true,
            group_name: name,
            robot_name:,
            message:    "Robot '#{robot_name}' left group '#{name}'"
          }.to_json
        end
      end
    end

    # Tool: Remember via group (syncs to all members)
    class GroupRememberTool < Tool
      description "Store information in a robot group's shared working memory (syncs to all members)"

      arguments do
        required(:group_name).filled(:string).description("Name of the robot group")
        required(:content).filled(:string).description("The content to remember")
        optional(:tags).array(:string).description("Optional tags for categorization")
        optional(:metadata).hash.description("Optional metadata key-value pairs")
      end

      def call(group_name:, content:, tags: [], metadata: {})
        log_info "GroupRememberTool called: group=#{group_name.inspect}, content=#{content[0..50].inspect}..."

        with_group(group_name) do |group|
          robot_name = Session.robot_name
          node_id    = group.remember(content, originator: robot_name, tags:, metadata:)

          log_info "Group memory stored: node_id=#{node_id}, group=#{group_name}"

          {
            success:    true,
            node_id:,
            group_name:,
            originator: robot_name,
            message:    "Memory stored and synced to all group members"
          }.to_json
        end
      rescue StandardError => e
        log_error "GroupRememberTool error: #{e.message}"
        failure(e.message)
      end
    end

    # Tool: Recall from group's shared memory
    class GroupRecallTool < Tool
      read_only!
      description "Search memories through a robot group's primary robot. Accepts the same " \
                  "timeframe, metadata, query_tags and with_relevance options as recall."

      arguments do
        required(:group_name).filled(:string).description("Name of the robot group")
        required(:query).filled(:string).description("Search query")
        optional(:limit).filled(:integer).description("Maximum number of results (default: 10)")
        optional(:strategy).filled(:string).description("Search strategy: 'vector', 'fulltext', or 'hybrid' (default: 'hybrid')")
        optional(:timeframe).filled(:string).description(
          "Time filter: 'auto' (extract from the query), natural language ('last week'), or ISO8601 'start..end'"
        )
        optional(:metadata).hash.description("Only memories whose metadata contains these key-value pairs")
        optional(:query_tags).array(:string).description("Tags to boost relevance scoring (with_relevance)")
        optional(:with_relevance).filled(:bool).description("Rank by the composite relevance score (default: false)")
      end

      def call(group_name:, query:, limit: 10, strategy: 'hybrid', **)
        log_info "GroupRecallTool called: group=#{group_name.inspect}, query=#{query.inspect}"

        with_group(group_name) do |group|
          guarded do
            rows    = group.recall(query, **recall_options(limit:, strategy:, **))
            results = recall_entries(rows)

            log_info "GroupRecallTool complete: found #{results.length} memories"

            success(group_name:, query:, strategy:, count: results.length, results:)
          end
        end
      end
    end

    # Tool: Promote a passive robot to active
    class PromoteRobotTool < Tool
      description "Promote a passive robot to active status in a group"

      arguments do
        required(:group_name).filled(:string).description("Name of the robot group")
        required(:robot_name).filled(:string).description("Name of the passive robot to promote")
      end

      def call(group_name:, robot_name:)
        log_info "PromoteRobotTool called: group=#{group_name.inspect}, robot=#{robot_name.inspect}"

        with_group(group_name) do |group|
          group.promote(robot_name)

          log_info "Robot #{robot_name} promoted to active in group #{group_name}"

          {
            success:    true,
            group_name:,
            robot_name:,
            message:    "Robot '#{robot_name}' promoted to active"
          }.to_json
        end
      rescue ArgumentError => e
        failure(e.message)
      end
    end

    # Tool: Trigger automatic failover
    class FailoverTool < Tool
      description "Trigger automatic failover - promotes first passive robot to active"

      arguments do
        required(:group_name).filled(:string).description("Name of the robot group")
      end

      def call(group_name:)
        log_info "FailoverTool called: group=#{group_name.inspect}"

        with_group(group_name) do |group|
          promoted = group.failover!

          log_info "Failover complete: #{promoted} promoted to active in group #{group_name}"

          {
            success:        true,
            group_name:,
            promoted_robot: promoted,
            message:        "Failover complete. Robot '#{promoted}' is now active."
          }.to_json
        end
      rescue RuntimeError => e
        failure(e.message)
      end
    end

    # Tool: Force sync all group members
    class SyncGroupTool < Tool
      description "Force synchronization of all group members' working memory"

      arguments do
        required(:group_name).filled(:string).description("Name of the robot group")
      end

      def call(group_name:)
        log_info "SyncGroupTool called: group=#{group_name.inspect}"

        with_group(group_name) do |group|
          result          = group.sync_all
          synced_nodes    = result[:synced_nodes]
          members_updated = result[:members_updated]
          summary         = "#{synced_nodes} nodes to #{members_updated} members"

          log_info "SyncGroupTool complete: synced #{summary}"

          {
            success:         true,
            group_name:,
            synced_nodes:,
            members_updated:,
            in_sync:         group.in_sync?,
            message:         "Synced #{summary}"
          }.to_json
        end
      end
    end

    # Tool: Get group's shared working memory contents
    class GetGroupWorkingMemoryTool < Tool
      read_only!
      description "Get all nodes in a group's shared working memory"

      arguments do
        required(:group_name).filled(:string).description("Name of the robot group")
      end

      def call(group_name:)
        log_info "GetGroupWorkingMemoryTool called: group=#{group_name.inspect}"

        with_group(group_name) do |group|
          contents = group.working_memory_contents.map { node_summary(it) }
          count    = contents.length
          status   = group.status

          log_info "GetGroupWorkingMemoryTool complete: #{count} nodes"

          {
            success:           true,
            group_name:,
            count:,
            token_count:       status[:working_memory_tokens],
            token_utilization: status[:token_utilization],
            contents:
          }.to_json
        end
      end
    end

    # Tool: Clear a group's shared working memory
    class ClearGroupWorkingMemoryTool < Tool
      description "Clear a robot group's shared working memory for every member. The memories stay in long-term memory."

      arguments do
        required(:group_name).filled(:string).description("Name of the robot group")
      end

      def call(group_name:)
        log_info "ClearGroupWorkingMemoryTool called: group=#{group_name.inspect}"

        with_group(group_name) do |group|
          guarded { success(group_name:, cleared: group.clear_working_memory) }
        end
      end
    end

    # Tool: Move working memory between group members
    class TransferWorkingMemoryTool < Tool
      description "Transfer working memory from one group member to another (e.g., hand off context " \
                  "before a robot leaves). Clears the source by default."

      arguments do
        required(:group_name).filled(:string).description("Name of the robot group")
        required(:from_robot).filled(:string).description("Member whose working memory is transferred")
        required(:to_robot).filled(:string).description("Member that receives it")
        optional(:clear_source).filled(:bool).description("Clear the source robot's working memory afterwards (default: true)")
      end

      def call(group_name:, from_robot:, to_robot:, clear_source: true)
        log_info "TransferWorkingMemoryTool called: group=#{group_name.inspect}, #{from_robot} -> #{to_robot}"

        with_group(group_name) do |group|
          guarded do
            transferred = group.transfer_working_memory(from_robot, to_robot, clear_source:)

            success(group_name:, from_robot:, to_robot:, clear_source:, transferred:)
          end
        end
      end
    end

    # Tool: Shutdown a robot group
    class ShutdownGroupTool < Tool
      destructive!
      description "Shutdown a robot group and release its resources"

      arguments do
        required(:name).filled(:string).description("Name of the robot group to shutdown")
      end

      def call(name:)
        log_info "ShutdownGroupTool called: name=#{name.inspect}"

        with_group(name) do
          GroupSession.remove_group(name)

          log_info "Group #{name} shutdown complete"

          { success: true, group_name: name, message: "Group '#{name}' has been shutdown" }.to_json
        end
      end
    end

    # All group tools for registration
    GROUP_TOOLS = [
      CreateGroupTool,
      ListGroupsTool,
      GetGroupStatusTool,
      JoinGroupTool,
      LeaveGroupTool,
      GroupRememberTool,
      GroupRecallTool,
      GetGroupWorkingMemoryTool,
      PromoteRobotTool,
      FailoverTool,
      SyncGroupTool,
      ClearGroupWorkingMemoryTool,
      TransferWorkingMemoryTool,
      ShutdownGroupTool
    ].freeze
  end
end
