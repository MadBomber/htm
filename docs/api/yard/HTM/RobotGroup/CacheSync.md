# Class HTM::RobotGroup::CacheSync <a id="class-HTM-RobotGroup-CacheSync"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/robot_group/cache_sync.rb |

Applies working memory change notifications from the group's channel to the
in-memory working memory of every member other than the robot that made the
change, and counts what it applied.

## Constants
### `HANDLERS` <a id="constant-HANDLERS"></a> <a id="HANDLERS-constant"></a>
Handler method for each notification event

## Public Class Methods
### `sync_attributes(node)` <a id="method-c-sync_attributes"></a> <a id="sync_attributes-class_method"></a>
Working memory attributes of a node, as WorkingMemory#add_from_sync takes them
- **`@param`** `node` [HTM::Models::Node]
- **`@return`** [Hash]

## Public Instance Methods
### `handle(event, node_id, origin_robot_id)` <a id="method-i-handle"></a> <a id="handle-instance_method"></a>
Applies one notification; unknown events are ignored
- **`@param`** `event` [Symbol] :added, :evicted or :cleared
- **`@param`** `node_id` [Integer, nil] Affected node (nil for :cleared)
- **`@param`** `origin_robot_id` [Integer] Robot that made the change
- **`@return`** [void]

### `initialize(members)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `members` [RobotGroup::Membership]
- **`@return`** [CacheSync] a new instance of CacheSync

### `stats()` <a id="method-i-stats"></a> <a id="stats-instance_method"></a>
- **`@return`** [Hash] Copy of { nodes_synced:, evictions_synced: }
