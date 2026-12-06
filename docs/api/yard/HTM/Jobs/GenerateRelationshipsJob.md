# Class HTM::Jobs::GenerateRelationshipsJob <a id="class-HTM-Jobs-GenerateRelationshipsJob"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | [HTM::Jobs::NodeLookup](NodeLookup.md) |
| **Defined in** | lib/htm/jobs/generate_relationships_job.rb |

Background job to compute and upsert weighted edges between nodes.

Runs after GenerateTagsJob and after GenerateEntitiesJob, so the node's tags
or entities are already present. An edge has two possible sources, each scored
as a Jaccard similarity:

    tags:     |tags(A) ∩ tags(B)| / |tags(A) ∪ tags(B)|
    entities: |entities(A) ∩ entities(B)| / |entities(A) ∪ entities(B)|

Entities are counted as the canonical entities standing for them, on active
nodes only. node_relationships holds one related_to edge per pair of nodes, so
the two scores are combined (see .combine): the edge's weight is the higher
score and its origin names the source that gave it, tag_cooccurrence or
entity_cooccurrence (tags on a tie).

Both directions are stored (A→B and B→A) so the CTE traversal only needs WHERE
source_id IN (seeds) with a plain btree index hit.

Edges with weight below MIN_WEIGHT_THRESHOLD are skipped. At most
MAX_EDGES_PER_NODE edges are created (highest-weight first).

## Constants
### `ENTITY_SQL` <a id="constant-ENTITY_SQL"></a> <a id="ENTITY_SQL-constant"></a>
Jaccard similarity of the canonical entities two active nodes mention, for
every node sharing an entity with the node bound twice, then the limit

### `ORIGINS` <a id="constant-ORIGINS"></a> <a id="ORIGINS-constant"></a>
Edge origins, in the order that settles a tie between equal scores

## Public Class Methods
### `combine(scored, limit: MAX_EDGES_PER_NODE)` <a id="method-c-combine"></a> <a id="combine-class_method"></a>
One candidate edge per neighbor from the candidates of each source: the
highest score wins and names the edge's origin; on a tie the source listed
first in `scored` does.
- **`@param`** `scored` [Hash{String => Array<Hash>}] origin => [{target_id:, weight:}]
- **`@param`** `limit` [Integer] most edges to keep, highest weight first
- **`@return`** [Array<Hash>] {target_id:, weight:, origin:}, by weight descending

### `perform(node_id:)` <a id="method-c-perform"></a> <a id="perform-class_method"></a>
Compute and persist relationship edges for a node.
- **`@param`** `node_id` [Integer] ID of the node to process

### `scored_edges(scored)` <a id="method-c-scored_edges"></a> <a id="scored_edges-class_method"></a>
Every candidate of every source, tagged with its origin
- **`@param`** `scored` [Hash{String => Array<Hash>}] origin => [{target_id:, weight:}]
- **`@return`** [Array<Hash>] {target_id:, weight: (Float), origin:}, in the order given

### `strongest(edges)` <a id="method-c-strongest"></a> <a id="strongest-class_method"></a>
The highest-scoring edge to each neighbor (the earliest of equals)
- **`@param`** `edges` [Array<Hash>] {target_id:, weight:, origin:}
- **`@return`** [Array<Hash>]
