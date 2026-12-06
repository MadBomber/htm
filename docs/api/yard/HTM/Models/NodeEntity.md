# Class HTM::Models::NodeEntity <a id="class-HTM-Models-NodeEntity"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/models/node_entity.rb |

NodeEntity: a mention, one node naming one entity as one surface text.

entity_id is the entity as resolved when the mention was written. A merge
never rewrites it; readers cover an entity's whole family instead
(Entity#family_ids), which is what keeps merges reversible.

## Constants
### `DETAILS` <a id="constant-DETAILS"></a> <a id="DETAILS-constant"></a>
What .link may record besides the mention's unique key

## Public Class Methods
### `carry(node, from_ids)` <a id="method-c-carry"></a> <a id="carry-class_method"></a>
Copy onto `node` the mentions of other nodes that its content names (the
surface text occurs in it), located in that content. A mention the node
already has is left as it is.
- **`@param`** `node` [HTM::Models::Node] the node taking the mentions
- **`@param`** `from_ids` [Array<Integer>] ids of the nodes whose mentions to copy
- **`@return`** [Array<NodeEntity>] the node's mentions that were copied or already there

### `link(node_id:, entity_id:, surface_text:, **details)` <a id="method-c-link"></a> <a id="link-class_method"></a>
Record that a node mentions an entity as `surface_text`, or return the mention
already there. Idempotent on (node_id, entity_id, surface_text): a repeat
leaves the stored details as they were.
- **`@param`** `node_id` [Integer]
- **`@param`** `entity_id` [Integer]
- **`@param`** `surface_text` [String] the entity as written in the node
- **`@param`** `details` [Hash] role:, start_offset:, end_offset:, confidence: (see DETAILS)
- **`@raise`** [ArgumentError] for an unknown detail
- **`@return`** [NodeEntity]

### `refit(node)` <a id="method-c-refit"></a> <a id="refit-class_method"></a>
Bring a node's mentions in line with its content after the content changed: a
mention whose surface text is still there is located again, the others are
deleted
- **`@param`** `node` [HTM::Models::Node]
- **`@return`** [Integer] mentions the node keeps

## Public Instance Methods
### `validate()` <a id="method-i-validate"></a> <a id="validate-instance_method"></a>
Not documented.
