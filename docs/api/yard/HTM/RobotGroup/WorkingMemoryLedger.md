# Class HTM::RobotGroup::WorkingMemoryLedger <a id="class-HTM-RobotGroup-WorkingMemoryLedger"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/robot_group/working_memory_ledger.rb |

The group's shared working memory as recorded in the database: the robot_nodes
rows whose working_memory flag is set for group members.

## Public Class Methods
### `flag(robot_id, node_id)` <a id="method-c-flag"></a> <a id="flag-class_method"></a>
Puts a node in a robot's working memory, creating the robot_nodes row if
needed
- **`@param`** `robot_id` [Integer]
- **`@param`** `node_id` [Integer]
- **`@return`** [HTM::Models::RobotNode]

### `node_ids_for(robot_id)` <a id="method-c-node_ids_for"></a> <a id="node_ids_for-class_method"></a>
- **`@param`** `robot_id` [Integer]
- **`@return`** [Array<Integer>] IDs of the nodes in that robot's working memory

### `release(robot_ids)` <a id="method-c-release"></a> <a id="release-class_method"></a>
Clears the working memory flags of the given robots
- **`@param`** `robot_ids` [Array<Integer>]
- **`@return`** [Integer] Number of flags cleared

### `robot_node(robot_id, node_id)` <a id="method-c-robot_node"></a> <a id="robot_node-class_method"></a>
The robot_nodes row linking a robot and a node; a new unsaved row if none
exists
- **`@param`** `robot_id` [Integer]
- **`@param`** `node_id` [Integer]
- **`@return`** [HTM::Models::RobotNode]

## Public Instance Methods
### `clear()` <a id="method-i-clear"></a> <a id="clear-instance_method"></a>
- **`@return`** [Integer] Number of working memory flags cleared for all members

### `contents()` <a id="method-i-contents"></a> <a id="contents-instance_method"></a>
- **`@return`** [Sequel::Dataset] Nodes in any member's working memory, newest first

### `in_sync?()` <a id="method-i-in_sync-3F"></a> <a id="in_sync?-instance_method"></a>
- **`@return`** [Boolean] true when every member's working memory holds the same nodes

### `initialize(members)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `members` [RobotGroup::Membership]
- **`@return`** [WorkingMemoryLedger] a new instance of WorkingMemoryLedger

### `share(node_id, except:)` <a id="method-i-share"></a> <a id="share-instance_method"></a>
Flags a node in the working memory of every member except one
- **`@param`** `node_id` [Integer]
- **`@param`** `except` [Integer] Robot that already has it
- **`@return`** [void]

### `sync_robot(robot_id)` <a id="method-i-sync_robot"></a> <a id="sync_robot-instance_method"></a>
Flags, for one robot, every node another member has in working memory
- **`@param`** `robot_id` [Integer]
- **`@return`** [Integer] Number of nodes newly flagged

### `transfer(from_id, to_id, options)` <a id="method-i-transfer"></a> <a id="transfer-instance_method"></a>
Flags, for one robot, every node in another robot's working memory
- **`@param`** `from_id` [Integer] Source robot
- **`@param`** `to_id` [Integer] Destination robot
- **`@param`** `options` [TransferOptions]
- **`@return`** [Integer] Number of nodes transferred
