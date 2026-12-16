# Class HTM::Robots::Teams::Archivist <a id="class-HTM-Robots-Teams-Archivist"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::Robots::Team](../Team.md) |
| **Defined in** | lib/htm/robots/teams/archivist.rb |

Lets memory decay: cold memories (not recalled for archivist.cold_after_days,
recalled at most archivist.max_access_count times and stated at most
archivist.max_restated_count times) that share a tag are replaced by one
digest node. A memory said again and again (nodes.restated_count) is not cold,
however old it is.

Digests, propositions and file chunks are never archived: digests would
compound, propositions belong to their source node, and file chunks are
re-synced from their file.

## Constants
### `SLUG` <a id="constant-SLUG"></a> <a id="SLUG-constant"></a>
Not documented.

### `SYSTEM_PROMPT` <a id="constant-SYSTEM_PROMPT"></a> <a id="SYSTEM_PROMPT-constant"></a>
Not documented.

## Public Class Methods
### `deepest_tag(node_rows)` <a id="method-c-deepest_tag"></a> <a id="deepest_tag-class_method"></a>
The most specific tag among one node's { node_id:, tag: } rows (most colons;
ties go to the later name)
- **`@return`** [String]

### `group_by_deepest_tag(rows, max_group:)` <a id="method-c-group_by_deepest_tag"></a> <a id="group_by_deepest_tag-class_method"></a>
Assigns each node to its deepest tag, then lists groups largest first
- **`@param`** `rows` [Array<Hash>] { node_id:, tag: } one per node/tag link
- **`@param`** `max_group` [Integer] most nodes per group
- **`@return`** [Array<Hash>] { tag:, node_ids: }

## Public Instance Methods
### `brief(group)` <a id="method-i-brief"></a> <a id="brief-instance_method"></a>
Not documented.

### `pending(limit)` <a id="method-i-pending"></a> <a id="pending-instance_method"></a>
Not documented.

### `tool_classes()` <a id="method-i-tool_classes"></a> <a id="tool_classes-instance_method"></a>
Not documented.
