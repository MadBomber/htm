# Class HTM::Jobs::GenerateRelationshipsJob <a id="class-HTM-Jobs-GenerateRelationshipsJob"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | [HTM::Jobs::NodeLookup](NodeLookup.md) |
| **Defined in** | lib/htm/jobs/generate_relationships_job.rb |

Background job to compute and upsert weighted edges between nodes.

Runs after GenerateEmbeddingJob and after GenerateEntitiesJob, so the node's
embedding or entities are already present. An edge has two possible sources:

    embedding: cosine similarity of the two nodes' embeddings, for the
               node's relationships.max_neighbors nearest neighbors that
               reach relationships.min_similarity
    entities:  |entities(A) ∩ entities(B)| / |entities(A) ∪ entities(B)|

Tags are not a source: a tag shared by half of memory relates nothing, and the
specific tags are rarely shared at all.

A proposition and its source, and two propositions of one source, are never
neighbors by embedding: node_links already records that they belong together
(derived_from).

Entities are counted as the canonical entities standing for them, on active
nodes only. node_relationships holds one related_to edge per pair of nodes, so
the two scores are combined (see .combine): the edge's weight is the higher
score and its origin names the source that gave it, embedding_similarity or
entity_cooccurrence (the embedding on a tie).

Both directions are stored (A→B and B→A) so the CTE traversal only needs WHERE
source_id IN (seeds) with a plain btree index hit.

Edges with weight below MIN_WEIGHT_THRESHOLD are skipped. At most
MAX_EDGES_PER_NODE entity edges are created (highest-weight first).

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
Compute and persist relationship edges for a node, logging (not raising) a
failure.
- **`@param`** `node_id` [Integer] ID of the node to process

### `relate(node_id)` <a id="method-c-relate"></a> <a id="relate-class_method"></a>
Compute and upsert the edges of a node
- **`@param`** `node_id` [Integer] ID of an active node
- **`@return`** [Integer] number of edge-pairs inserted or updated

### `scored_edges(scored)` <a id="method-c-scored_edges"></a> <a id="scored_edges-class_method"></a>
Every candidate of every source, tagged with its origin
- **`@param`** `scored` [Hash{String => Array<Hash>}] origin => [{target_id:, weight:}]
- **`@return`** [Array<Hash>] {target_id:, weight: (Float), origin:}, in the order given

### `strongest(edges)` <a id="method-c-strongest"></a> <a id="strongest-class_method"></a>
The highest-scoring edge to each neighbor (the earliest of equals)
- **`@param`** `edges` [Array<Hash>] {target_id:, weight:, origin:}
- **`@return`** [Array<Hash>]
