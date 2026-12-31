# frozen_string_literal: true

require 'forwardable'
require_relative 'robot_group/membership'
require_relative 'robot_group/working_memory_ledger'
require_relative 'robot_group/cache_sync'

class HTM
  # Coordinates multiple robots with shared working memory and automatic failover.
  #
  # RobotGroup provides application-level coordination for multiple HTM robots,
  # enabling them to share a common working memory context. Key capabilities include:
  #
  # - **Shared Working Memory**: All group members have access to the same context
  # - **Active/Passive Roles**: Active robots participate in conversations; passive
  #   robots maintain synchronized context for instant failover
  # - **Real-time Sync**: PostgreSQL LISTEN/NOTIFY enables immediate synchronization
  # - **Failover**: When an active robot fails, a passive robot takes over instantly
  # - **Dynamic Scaling**: Add or remove robots at runtime
  #
  # @example High-availability customer support setup
  #   group = HTM::RobotGroup.new(
  #     name: 'customer-support',
  #     active: ['primary-agent'],
  #     passive: ['standby-agent'],
  #     max_tokens: 8000
  #   )
  #
  #   # Add shared context
  #   group.remember('Customer prefers email communication.')
  #   group.remember('Open ticket #789 regarding billing issue.')
  #
  #   # Query shared memory
  #   results = group.recall('billing', limit: 5)
  #
  #   # Simulate failover
  #   group.failover!  # Promotes standby to active
  #
  #   # Cleanup
  #   group.shutdown
  #
  # @see HTM::WorkingMemoryChannel Low-level pub/sub mechanism
  #
  class RobotGroup
    extend Forwardable

    # Name of the robot group
    # @return [String]
    attr_reader :name

    # Namespace of the group and its members
    # @return [String]
    def namespace = @members.namespace

    # The pub/sub channel used for real-time synchronization
    # @return [HTM::WorkingMemoryChannel]
    attr_reader :channel

    # @!method max_tokens
    #   Maximum token budget for working memory
    #   @return [Integer]
    # @!method member?(robot_name)
    #   @return [Boolean] true if robot_name is an active or passive member
    # @!method active?(robot_name)
    #   @return [Boolean] true if robot_name is an active member
    # @!method passive?(robot_name)
    #   @return [Boolean] true if robot_name is a passive member
    # @!method member_ids
    #   @return [Array<Integer>] Database IDs of all members
    # @!method active_robot_names
    #   @return [Array<String>] Names of the active members
    # @!method passive_robot_names
    #   @return [Array<String>] Names of the passive members
    # @!method remove(robot_name)
    #   Removes a robot from the group and clears its working memory flags.
    #   Does nothing if robot_name is not a member.
    #   @return [Integer, nil]
    # @!method promote(robot_name)
    #   Promotes a passive robot to active status.
    #   @raise [ArgumentError] if robot_name is not a passive member
    # @!method demote(robot_name)
    #   Demotes an active robot to passive status.
    #   @raise [ArgumentError] if robot_name is not active or is the last active robot
    # @!method failover!
    #   Promotes the first passive robot to active.
    #   @return [String] Name of the promoted robot
    #   @raise [RuntimeError] if no passive robots are available
    def_delegators :@members, :max_tokens, :member?, :active?, :passive?, :member_ids,
                   :active_robot_names, :passive_robot_names, :remove, :promote, :demote, :failover!

    # @!method working_memory_contents
    #   Nodes in any member's working memory, newest first.
    #   @return [Sequel::Dataset]
    # @!method in_sync?
    #   @return [Boolean] true when every member's working memory holds the same nodes
    def_delegator :ledger, :contents, :working_memory_contents
    def_delegator :ledger, :in_sync?

    # @!method member(robot_name)
    #   A member's HTM instance, for its in-memory working memory.
    #   @param robot_name [String]
    #   @return [HTM]
    #   @raise [ArgumentError] if robot_name is not a member
    def_delegator :@members, :fetch!, :member

    # @!method sync_stats
    #   @return [Hash] Copy of { nodes_synced:, evictions_synced: }
    def_delegator :@sync, :stats, :sync_stats

    # The database and namespace a group works in
    Place = Data.define(:db_config, :namespace) do
      def initialize(db_config: HTM::Database.default_config, namespace: nil)
        super(db_config:, namespace: HTM::Namespace.chosen(namespace))
      end
    end

    # Creates a new robot group with optional initial members.
    #
    # Initializes the group, sets up the PostgreSQL pub/sub channel for real-time
    # synchronization, and registers initial active and passive robots.
    #
    # @param name [String] Unique name for this robot group
    # @param active [Array<String>] Names of robots to add as active members
    # @param passive [Array<String>] Names of robots to add as passive (standby) members
    # @param max_tokens [Integer] Maximum token budget for shared working memory
    # @param db_config [Hash] PostgreSQL connection config (defaults to HTM::Database.default_config)
    # @param namespace [String, nil] Namespace of every member (default: the current one). Groups of one
    #   name in two namespaces are two groups.
    #
    # @example Create a group with one active and one passive robot
    #   group = HTM::RobotGroup.new(
    #     name: 'support-team',
    #     active: ['agent-1'],
    #     passive: ['agent-2'],
    #     max_tokens: 4000
    #   )
    #
    # @example Create an empty group and add members later
    #   group = HTM::RobotGroup.new(name: 'dynamic-team')
    #   group.add_active('agent-1')
    #   group.add_passive('agent-2')
    #
    # @raise [ArgumentError] for an unknown option or a name that is too long
    #
    def initialize(name:, active: [], passive: [], max_tokens: 4000, **place)
      place    = Place.new(**place)
      @name    = name
      @members = Membership.new(max_tokens: max_tokens, namespace: place.namespace)
      @sync    = CacheSync.new(@members)
      @channel = HTM::WorkingMemoryChannel.new(name, place.db_config, namespace:)

      # Apply other robots' working memory changes to our members' caches
      @channel.on_change do |event, node_id, origin_robot_id|
        HTM::Namespace.with(namespace) { @sync.handle(event, node_id, origin_robot_id) }
      end
      @channel.start_listening

      active.each  { add_active(it) }
      passive.each { add_passive(it) }
    end

    # Shuts down the group by stopping the listener thread.
    #
    # Should be called when the group is no longer needed to release resources
    # and close the PostgreSQL listener connection.
    #
    # @return [void]
    #
    def shutdown
      @channel.stop_listening
    end

    # Adds a robot as an active member of the group.
    #
    # Active robots can add memories and respond to queries. The new robot
    # is automatically synchronized with existing shared working memory.
    #
    # @param robot_name [String] Unique name for the robot
    # @return [Integer] The robot's database ID
    # @raise [ArgumentError] if robot_name is already a member
    #
    def add_active(robot_name) = enrolled(@members.add_active(robot_name))

    # Adds a robot as a passive (standby) member of the group.
    #
    # Passive robots maintain synchronized working memory but don't handle
    # queries directly. They serve as hot standbys for failover.
    #
    # @param robot_name [String] Unique name for the robot
    # @return [Integer] The robot's database ID
    # @raise [ArgumentError] if robot_name is already a member
    #
    def add_passive(robot_name) = enrolled(@members.add_passive(robot_name))

    # Adds content to shared working memory for all group members.
    #
    # The memory is created by the specified originator (or first active robot)
    # and automatically synchronized to all other members via database and
    # real-time notifications.
    #
    # @param content [String] The content to remember
    # @param originator [String, nil] Name of the robot creating the memory (optional)
    # @return [Integer] The node ID of the created memory
    # @raise [RuntimeError] if no active robots exist in the group
    #
    # @example Add memory with specific originator
    #   node_id = group.remember('Escalated to billing department.', originator: 'agent-2')
    #
    def remember(content, originator: nil, **)
      primary  = @members.primary(originator)
      node_id  = primary.remember(content, **)
      robot_id = primary.robot_id

      # Sync to other members' working memory in the database, then notify
      # their in-memory caches
      ledger.share(node_id, except: robot_id)
      @channel.notify(:added, node_id: node_id, robot_id: robot_id)

      node_id
    end

    # Recalls memories using the first active robot (all members share the
    # same working memory).
    #
    # @param query [String] The search query
    # @return [Array] Matching memories (format depends on options)
    # @raise [RuntimeError] if no active robots exist in the group
    #
    def recall(query, **)
      @members.primary.recall(query, **)
    end

    # Clears shared working memory for all group members.
    #
    # Updates database flags and notifies all members to clear their
    # in-memory caches.
    #
    # @return [Integer] Number of robot_node records updated
    #
    def clear_working_memory
      count = ledger.clear

      primary = @members.first_member
      return 0 unless primary

      primary.clear_working_memory
      @channel.notify(:cleared, node_id: nil, robot_id: primary.robot_id)

      count
    end

    # Synchronizes a specific robot to match the group's shared working memory.
    #
    # Copies working memory flags from other members to the specified robot,
    # then loads those nodes into its in-memory working memory, ensuring it
    # has access to all shared context.
    #
    # @param robot_name [String] Name of the robot to synchronize
    # @return [Integer] Number of nodes newly flagged in the database
    # @raise [ArgumentError] if robot_name is not a member
    #
    def sync_robot(robot_name)
      htm   = @members.fetch!(robot_name)
      count = ledger.sync_robot(htm.robot_id)
      self.class.refill(htm)
      count
    end

    # Loads the nodes the database marks as in a member's working memory
    # into its in-memory working memory (within its token budget)
    #
    # @param htm [HTM] A member's HTM instance
    # @return [Integer] Nodes now in its working memory
    def self.refill(htm) = htm.working_memory.restore(htm.robot_id)

    # Synchronizes all members to a consistent state.
    #
    # @return [Hash] Sync results with :synced_nodes and :members_updated counts
    #
    def sync_all
      counts = @members.all.keys.map { sync_robot(it) }.select(&:positive?)

      { synced_nodes: counts.sum, members_updated: counts.size }
    end

    # Transfers working memory from one robot to another.
    #
    # Copies all working memory node references from the source robot to the
    # target robot, optionally clearing the source.
    #
    # @param from_robot [String] Name of the source robot
    # @param to_robot [String] Name of the destination robot
    # @param clear_source [Boolean] Clear the source robot's working memory afterwards
    # @option options [Boolean] :clear_source Whether to clear source's working memory after transfer (default: true)
    # @return [Integer] Number of nodes transferred
    # @raise [ArgumentError] if either robot is not a member
    #
    # @example Transfer without clearing source
    #   transferred = group.transfer_working_memory('agent-1', 'agent-2', clear_source: false)
    #
    def transfer_working_memory(from_robot, to_robot, clear_source: true)
      options = TransferOptions.new(clear_source:)
      from = @members.fetch!(from_robot)
      to   = @members.fetch!(to_robot)

      count = ledger.transfer(from.robot_id, to.robot_id, options)
      self.class.refill(to)
      from.working_memory.clear if clear_source
      count
    end

    # Returns comprehensive status information about the group.
    #
    # @return [Hash] Status hash with the following keys:
    # @option return [String] :name Group name
    # @option return [Array<String>] :active Names of active robots
    # @option return [Array<String>] :passive Names of passive robots
    # @option return [Integer] :total_members Total number of members
    # @option return [Integer] :working_memory_nodes Number of nodes in shared memory
    # @option return [Integer] :working_memory_tokens Total tokens in shared memory
    # @option return [Integer] :max_tokens Maximum token budget
    # @option return [Float] :token_utilization Ratio of used to max tokens (0.0-1.0)
    # @option return [Boolean] :in_sync Whether all members are synchronized
    #
    def status
      contents   = working_memory_contents
      tokens     = contents.sum { it.token_count || 0 }
      max_tokens = @members.max_tokens

      {
        name: @name,
        active: active_robot_names,
        passive: passive_robot_names,
        total_members: member_ids.length,
        working_memory_nodes: contents.count,
        working_memory_tokens: tokens,
        max_tokens: max_tokens,
        token_utilization: max_tokens.positive? ? (tokens.to_f / max_tokens).round(2) : 0,
        in_sync: in_sync?
      }
    end

    # Every public method works in the group's namespace
    HTM::Namespace::Bound.wrap(self, public_instance_methods - Object.public_instance_methods - %i[name namespace channel])

    private

    def ledger = WorkingMemoryLedger.new(@members)

    # Brings a new member up to date with the group, in the database and in
    # its in-memory working memory, and returns its robot id
    def enrolled(htm)
      robot_id = htm.robot_id
      if member_ids.length > 1
        ledger.sync_robot(robot_id)
        self.class.refill(htm)
      end
      robot_id
    end
  end
end
