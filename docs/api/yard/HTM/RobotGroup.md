# Class HTM::RobotGroup <a id="class-HTM-RobotGroup"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | Forwardable |
| **Defined in** | lib/htm/robot_group.rb, lib/htm/robot_group/cache_sync.rb, lib/htm/robot_group/membership.rb, lib/htm/robot_group/working_memory_ledger.rb |

Coordinates multiple robots with shared working memory and automatic failover.

RobotGroup provides application-level coordination for multiple HTM robots,
enabling them to share a common working memory context. Key capabilities
include:

*   **Shared Working Memory**: All group members have access to the same
    context
*   **Active/Passive Roles**: Active robots participate in conversations;
    passive robots maintain synchronized context for instant failover
*   **Real-time Sync**: PostgreSQL LISTEN/NOTIFY enables immediate
    synchronization
*   **Failover**: When an active robot fails, a passive robot takes over
    instantly
*   **Dynamic Scaling**: Add or remove robots at runtime

- **`@see`** `HTM::WorkingMemoryChannel` Low-level pub/sub mechanism

**@example High-availability customer support setup**
```ruby
group = HTM::RobotGroup.new(
  name: 'customer-support',
  active: ['primary-agent'],
  passive: ['standby-agent'],
  max_tokens: 8000
)

# Add shared context
group.remember('Customer prefers email communication.')
group.remember('Open ticket #789 regarding billing issue.')

# Query shared memory
results = group.recall('billing', limit: 5)

# Simulate failover
group.failover!  # Promotes standby to active

# Cleanup
group.shutdown
```

## Attributes
### `channel` [R] <a id="attribute-i-channel"></a> <a id="channel-instance_method"></a>
The pub/sub channel used for real-time synchronization
- **`@return`** [HTM::WorkingMemoryChannel]

### `name` [R] <a id="attribute-i-name"></a> <a id="name-instance_method"></a>
Name of the robot group
- **`@return`** [String]

## Public Class Methods
### `refill(htm)` <a id="method-c-refill"></a> <a id="refill-class_method"></a>
Loads the nodes the database marks as in a member's working memory into its
in-memory working memory (within its token budget)
- **`@param`** `htm` [HTM] A member's HTM instance
- **`@return`** [Integer] Nodes now in its working memory

## Public Instance Methods
### `active?(robot_name)` <a id="method-i-active-3F"></a> <a id="active?-instance_method"></a>
- **`@return`** [Boolean] true if robot_name is an active member

### `active_robot_names()` <a id="method-i-active_robot_names"></a> <a id="active_robot_names-instance_method"></a>
- **`@return`** [Array<String>] Names of the active members

### `add_active(robot_name)` <a id="method-i-add_active"></a> <a id="add_active-instance_method"></a>
Adds a robot as an active member of the group.

Active robots can add memories and respond to queries. The new robot is
automatically synchronized with existing shared working memory.
- **`@param`** `robot_name` [String] Unique name for the robot
- **`@raise`** [ArgumentError] if robot_name is already a member
- **`@return`** [Integer] The robot's database ID

### `add_passive(robot_name)` <a id="method-i-add_passive"></a> <a id="add_passive-instance_method"></a>
Adds a robot as a passive (standby) member of the group.

Passive robots maintain synchronized working memory but don't handle queries
directly. They serve as hot standbys for failover.
- **`@param`** `robot_name` [String] Unique name for the robot
- **`@raise`** [ArgumentError] if robot_name is already a member
- **`@return`** [Integer] The robot's database ID

### `clear_working_memory()` <a id="method-i-clear_working_memory"></a> <a id="clear_working_memory-instance_method"></a>
Clears shared working memory for all group members.

Updates database flags and notifies all members to clear their in-memory
caches.
- **`@return`** [Integer] Number of robot_node records updated

### `demote(robot_name)` <a id="method-i-demote"></a> <a id="demote-instance_method"></a>
Demotes an active robot to passive status.
- **`@raise`** [ArgumentError] if robot_name is not active or is the last active robot

### `failover!()` <a id="method-i-failover-21"></a> <a id="failover!-instance_method"></a>
Promotes the first passive robot to active.
- **`@raise`** [RuntimeError] if no passive robots are available
- **`@return`** [String] Name of the promoted robot

### `in_sync?()` <a id="method-i-in_sync-3F"></a> <a id="in_sync?-instance_method"></a>
- **`@return`** [Boolean] true when every member's working memory holds the same nodes

### `initialize(name:, active: [], passive: [], max_tokens: 4000, db_config: HTM::Database.default_config)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
Creates a new robot group with optional initial members.

Initializes the group, sets up the PostgreSQL pub/sub channel for real-time
synchronization, and registers initial active and passive robots.
- **`@param`** `name` [String] Unique name for this robot group
- **`@param`** `active` [Array<String>] Names of robots to add as active members
- **`@param`** `passive` [Array<String>] Names of robots to add as passive (standby) members
- **`@param`** `max_tokens` [Integer] Maximum token budget for shared working memory
- **`@param`** `db_config` [Hash] PostgreSQL connection config (defaults to HTM::Database.default_config)
- **`@return`** [RobotGroup] a new instance of RobotGroup

**@example Create a group with one active and one passive robot**
```ruby
group = HTM::RobotGroup.new(
  name: 'support-team',
  active: ['agent-1'],
  passive: ['agent-2'],
  max_tokens: 4000
)
```

**@example Create an empty group and add members later**
```ruby
group = HTM::RobotGroup.new(name: 'dynamic-team')
group.add_active('agent-1')
group.add_passive('agent-2')
```

### `max_tokens()` <a id="method-i-max_tokens"></a> <a id="max_tokens-instance_method"></a>
Maximum token budget for working memory
- **`@return`** [Integer]

### `member(robot_name)` <a id="method-i-member"></a> <a id="member-instance_method"></a>
A member's HTM instance, for its in-memory working memory.
- **`@param`** `robot_name` [String]
- **`@raise`** [ArgumentError] if robot_name is not a member
- **`@return`** [HTM]

### `member?(robot_name)` <a id="method-i-member-3F"></a> <a id="member?-instance_method"></a>
- **`@return`** [Boolean] true if robot_name is an active or passive member

### `member_ids()` <a id="method-i-member_ids"></a> <a id="member_ids-instance_method"></a>
- **`@return`** [Array<Integer>] Database IDs of all members

### `passive?(robot_name)` <a id="method-i-passive-3F"></a> <a id="passive?-instance_method"></a>
- **`@return`** [Boolean] true if robot_name is a passive member

### `passive_robot_names()` <a id="method-i-passive_robot_names"></a> <a id="passive_robot_names-instance_method"></a>
- **`@return`** [Array<String>] Names of the passive members

### `promote(robot_name)` <a id="method-i-promote"></a> <a id="promote-instance_method"></a>
Promotes a passive robot to active status.
- **`@raise`** [ArgumentError] if robot_name is not a passive member

### `recall(query)` <a id="method-i-recall"></a> <a id="recall-instance_method"></a>
Recalls memories using the first active robot (all members share the same
working memory).
- **`@param`** `query` [String] The search query
- **`@raise`** [RuntimeError] if no active robots exist in the group
- **`@return`** [Array] Matching memories (format depends on options)

### `remember(content, originator: nil)` <a id="method-i-remember"></a> <a id="remember-instance_method"></a>
Adds content to shared working memory for all group members.

The memory is created by the specified originator (or first active robot) and
automatically synchronized to all other members via database and real-time
notifications.
- **`@param`** `content` [String] The content to remember
- **`@param`** `originator` [String, nil] Name of the robot creating the memory (optional)
- **`@raise`** [RuntimeError] if no active robots exist in the group
- **`@return`** [Integer] The node ID of the created memory

**@example Add memory with specific originator**
```ruby
node_id = group.remember('Escalated to billing department.', originator: 'agent-2')
```

### `remove(robot_name)` <a id="method-i-remove"></a> <a id="remove-instance_method"></a>
Removes a robot from the group and clears its working memory flags. Does
nothing if robot_name is not a member.
- **`@return`** [Integer, nil]

### `shutdown()` <a id="method-i-shutdown"></a> <a id="shutdown-instance_method"></a>
Shuts down the group by stopping the listener thread.

Should be called when the group is no longer needed to release resources and
close the PostgreSQL listener connection.
- **`@return`** [void]

### `status()` <a id="method-i-status"></a> <a id="status-instance_method"></a>
Returns comprehensive status information about the group.
- **`@option`** `return[:name]` [String] Group name
- **`@option`** `return[:active]` [Array<String>] Names of active robots
- **`@option`** `return[:passive]` [Array<String>] Names of passive robots
- **`@option`** `return[:total_members]` [Integer] Total number of members
- **`@option`** `return[:working_memory_nodes]` [Integer] Number of nodes in shared memory
- **`@option`** `return[:working_memory_tokens]` [Integer] Total tokens in shared memory
- **`@option`** `return[:max_tokens]` [Integer] Maximum token budget
- **`@option`** `return[:token_utilization]` [Float] Ratio of used to max tokens (0.0-1.0)
- **`@option`** `return[:in_sync]` [Boolean] Whether all members are synchronized
- **`@param`** `return` [Hash] a customizable set of options
- **`@return`** [Hash] Status hash with the following keys:

### `sync_all()` <a id="method-i-sync_all"></a> <a id="sync_all-instance_method"></a>
Synchronizes all members to a consistent state.
- **`@return`** [Hash] Sync results with :synced_nodes and :members_updated counts

### `sync_robot(robot_name)` <a id="method-i-sync_robot"></a> <a id="sync_robot-instance_method"></a>
Synchronizes a specific robot to match the group's shared working memory.

Copies working memory flags from other members to the specified robot, then
loads those nodes into its in-memory working memory, ensuring it has access to
all shared context.
- **`@param`** `robot_name` [String] Name of the robot to synchronize
- **`@raise`** [ArgumentError] if robot_name is not a member
- **`@return`** [Integer] Number of nodes newly flagged in the database

### `sync_stats()` <a id="method-i-sync_stats"></a> <a id="sync_stats-instance_method"></a>
- **`@return`** [Hash] Copy of { nodes_synced:, evictions_synced: }

### `transfer_working_memory(from_robot, to_robot, clear_source: true)` <a id="method-i-transfer_working_memory"></a> <a id="transfer_working_memory-instance_method"></a>
Transfers working memory from one robot to another.

Copies all working memory node references from the source robot to the target
robot, optionally clearing the source.
- **`@option`** `options[:clear_source]` [Boolean] Whether to clear source's working memory after transfer (default: true)
- **`@param`** `from_robot` [String] Name of the source robot
- **`@param`** `to_robot` [String] Name of the destination robot
- **`@param`** `clear_source` [Boolean] Clear the source robot's working memory afterwards
- **`@param`** `options` [Hash] a customizable set of options
- **`@raise`** [ArgumentError] if either robot is not a member
- **`@return`** [Integer] Number of nodes transferred

**@example Transfer without clearing source**
```ruby
transferred = group.transfer_working_memory('agent-1', 'agent-2', clear_source: false)
```

### `working_memory_contents()` <a id="method-i-working_memory_contents"></a> <a id="working_memory_contents-instance_method"></a>
Nodes in any member's working memory, newest first.
- **`@return`** [Sequel::Dataset]
