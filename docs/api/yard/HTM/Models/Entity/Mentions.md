# Module HTM::Models::Entity::Mentions <a id="module-HTM-Models-Entity-Mentions"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/models/entity.rb |

The nodes that mention an entity, and when

## Public Instance Methods
### `first_seen_at()` <a id="method-i-first_seen_at"></a> <a id="first_seen_at-instance_method"></a>
Event time (occurred_at) of the earliest active node mentioning it
- **`@return`** [Time, nil]

### `last_seen_at()` <a id="method-i-last_seen_at"></a> <a id="last_seen_at-instance_method"></a>
Event time (occurred_at) of the latest active node mentioning it
- **`@return`** [Time, nil]

### `mention_count()` <a id="method-i-mention_count"></a> <a id="mention_count-instance_method"></a>
How many active nodes mention this entity or anything merged into it
- **`@return`** [Integer]

### `mentions()` <a id="method-i-mentions"></a> <a id="mentions-instance_method"></a>
The node_entities rows of this entity's family on active nodes
- **`@return`** [Sequel::Dataset] of HTM::Models::NodeEntity

### `nodes()` <a id="method-i-nodes"></a> <a id="nodes-instance_method"></a>
Active nodes mentioning this entity or anything merged into it
- **`@return`** [Sequel::Dataset] of HTM::Models::Node
