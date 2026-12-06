# Module HTM::Robots::Neighbors <a id="module-HTM-Robots-Neighbors"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/robots/neighbors.rb |

Nearest-neighbor lookups the consolidator and contradiction teams share

## Public Class Methods
### `unreviewed_with_nearest(unreviewed, limit:, neighbors:)` <a id="method-c-unreviewed_with_nearest"></a> <a id="unreviewed_with_nearest-class_method"></a>
Up to `limit` unreviewed nodes with embeddings, each with its `neighbors`
nearest active nodes by cosine distance

A node with no neighbor still appears once (neighbor_id nil), so the team can
mark it reviewed. A proposition is never paired with the node it came from,
nor with a sibling proposition of the same source.
- **`@param`** `unreviewed` [Sequel::SQL::Expression] condition on alias n
- **`@param`** `limit` [Integer] nodes to return
- **`@param`** `neighbors` [Integer] neighbors per node
- **`@return`** [Array<Hash>] :node_id, :neighbor_id, :distance, :shared_tags
(how many tags, counting ancestors, the two have in common: nodes
tagged "a:b" and "a:c" share "a")
