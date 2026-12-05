# Module HTM::Models::Node::SoftDeletion <a id="module-HTM-Models-Node-SoftDeletion"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/models/node.rb |

Soft deletion that cascades to the node's robot_nodes and node_tags

## Public Instance Methods
### `deleted?()` <a id="method-i-deleted-3F"></a> <a id="deleted?-instance_method"></a>
Check if node is soft-deleted
- **`@return`** [Boolean] true if deleted_at is set

### `restore!()` <a id="method-i-restore-21"></a> <a id="restore!-instance_method"></a>
Restore a soft-deleted node, with its robot_nodes, node_tags and the
propositions soft-deleted along with it (same deleted_at)
- **`@raise`** [HTM::ValidationError] when an active node already holds the same content
- **`@return`** [Boolean] true if restored successfully

### `soft_delete!()` <a id="method-i-soft_delete-21"></a> <a id="soft_delete!-instance_method"></a>
Soft delete - mark node as deleted without removing from database
- **`@return`** [Boolean] true if soft deleted successfully
