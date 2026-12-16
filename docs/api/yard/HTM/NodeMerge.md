# Module HTM::NodeMerge <a id="module-HTM-NodeMerge"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/node_merge.rb |

Folding duplicate nodes into the node that survives them: plain database
operations, shared by the consolidator's merge
(HTM::Robots::Actions.merge_nodes) and the write-time merge of near duplicates
(HTM::NearDuplicate).

The kept node takes each dropped node's tags, robot links, access count and
restated count, and the entity mentions its own content names; its event span
widens to cover theirs. A dropped node is soft-deleted and linked merged_into
the kept node, so HTM#restore and HTM#timeline work on it.

Every merge takes one transaction-scoped advisory lock (.lock), so two merges
never run at once: a caller that takes the lock first and then reads its nodes
sees what the merge before it did.

**`@example`**
```ruby
HTM.db.transaction do
  HTM::NodeMerge.lock
  HTM::NodeMerge.fold(keep, [duplicate], process: :dedup, reason: 'near-duplicate')
end
```

## Constants
### `LOCK_KEY` <a id="constant-LOCK_KEY"></a> <a id="LOCK_KEY-constant"></a>
The advisory lock every node merge holds (an arbitrary number, HTM's own)

## Public Class Methods
### `absorb_node(keep, drop)` <a id="method-c-absorb_node"></a> <a id="absorb_node-class_method"></a>
Moves `drop`'s tags, robot links, access count and restated count onto `keep`,
and copies its entity mentions that `keep`'s content names
(HTM::Models::NodeEntity.carry)
- **`@param`** `keep` [HTM::Models::Node]
- **`@param`** `drop` [HTM::Models::Node]
- **`@return`** [void]

### `add_counts(keep_id, drop)` <a id="method-c-add_counts"></a> <a id="add_counts-class_method"></a>
Adds `drop`'s access count and restated count to node `keep_id`, and gives it
the later of the two last_accessed times, without touching updated_at
- **`@param`** `keep_id` [Integer]
- **`@param`** `drop` [HTM::Models::Node] read afresh, so a count changed since it was loaded is not lost
- **`@return`** [Integer] rows updated

### `fold(keep, drops, **link)` <a id="method-c-fold"></a> <a id="fold-class_method"></a>
Folds `drops` into `keep` in one transaction, under the merge lock
- **`@param`** `keep` [HTM::Models::Node] the node that survives (active)
- **`@param`** `drops` [Array<HTM::Models::Node>] the nodes folded into it (active)
- **`@param`** `link` [Hash] details of each merged_into link: robot_id:, process:, reason:
(see HTM::Models::NodeLink.link_values)
- **`@return`** [Array<Integer>] the dropped nodes' ids

### `fold_node(keep, drop, **link)` <a id="method-c-fold_node"></a> <a id="fold_node-class_method"></a>
Moves `drop` into `keep`, then soft-deletes it, linked merged_into `keep`
- **`@param`** `keep` [HTM::Models::Node]
- **`@param`** `drop` [HTM::Models::Node]
- **`@param`** `link` [Hash] details of the merged_into link
- **`@return`** [void]

### `lock()` <a id="method-c-lock"></a> <a id="lock-class_method"></a>
Waits for the merge lock and holds it until the surrounding transaction ends.
Taking it again in the same transaction is harmless.
- **`@return`** [void]

### `move_robot_link(link, keep_id)` <a id="method-c-move_robot_link"></a> <a id="move_robot_link-class_method"></a>
Points `link` at node `keep_id`, folding it into the robot's existing link to
that node when there is one
- **`@param`** `link` [HTM::Models::RobotNode]
- **`@param`** `keep_id` [Integer]
- **`@return`** [void]

### `widen_span(keep, drops)` <a id="method-c-widen_span"></a> <a id="widen_span-class_method"></a>
Stretches `keep`'s event span over `drops`' (earliest start, latest end),
without touching updated_at
- **`@param`** `keep` [HTM::Models::Node]
- **`@param`** `drops` [Array<HTM::Models::Node>]
- **`@return`** [void]
