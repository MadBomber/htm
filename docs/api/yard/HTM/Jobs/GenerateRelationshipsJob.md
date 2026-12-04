# Class HTM::Jobs::GenerateRelationshipsJob <a id="class-HTM-Jobs-GenerateRelationshipsJob"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | [HTM::Jobs::NodeLookup](NodeLookup.md) |
| **Defined in** | lib/htm/jobs/generate_relationships_job.rb |

Background job to compute and upsert weighted edges between nodes.

Runs after GenerateTagsJob so the node's tags are already present. For each
node, finds all other nodes sharing at least one tag and computes Jaccard
similarity as the edge weight:

    weight = |tags(A) ∩ tags(B)| / |tags(A) ∪ tags(B)|

Both directions are stored (A→B and B→A) so the CTE traversal only needs WHERE
source_id IN (seeds) with a plain btree index hit.

Edges with weight below MIN_WEIGHT_THRESHOLD are skipped. At most
MAX_EDGES_PER_NODE edges are created (highest-weight first).

## Public Class Methods
### `perform(node_id:)` <a id="method-c-perform"></a> <a id="perform-class_method"></a>
Compute and persist relationship edges for a node.
- **`@param`** `node_id` [Integer] ID of the node to process
