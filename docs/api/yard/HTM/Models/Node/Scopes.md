# Module HTM::Models::Node::Scopes <a id="module-HTM-Models-Node-Scopes"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/models/node.rb |

Dataset methods (scopes), also available as Node class methods

## Public Instance Methods
### `active()` <a id="method-i-active"></a> <a id="active-instance_method"></a>
Not documented.

### `by_robot(robot_id)` <a id="method-i-by_robot"></a> <a id="by_robot-instance_method"></a>
Not documented.

### `chronological()` <a id="method-i-chronological"></a> <a id="chronological-instance_method"></a>
Oldest event first

### `current_at(time)` <a id="method-i-current_at"></a> <a id="current_at-instance_method"></a>
Nodes whose state was true at `time`: valid from (or occurred) at or before
it, and not invalidated by then

### `deleted()` <a id="method-i-deleted"></a> <a id="deleted-instance_method"></a>
Soft delete scopes

### `deleted_before(time)` <a id="method-i-deleted_before"></a> <a id="deleted_before-instance_method"></a>
Not documented.

### `extracted_propositions()` <a id="method-i-extracted_propositions"></a> <a id="extracted_propositions-instance_method"></a>
Propositions the propositions job stored: each carries a derived_from link
made by that job. A file chunk, or a node remembered with status extracted, is
not one.

### `from_source(source_id)` <a id="method-i-from_source"></a> <a id="from_source-instance_method"></a>
Not documented.

### `from_sources(ids)` <a id="method-i-from_sources"></a> <a id="from_sources-instance_method"></a>
Nodes extracted from any of the given source nodes (derived_from links)
- **`@param`** `ids` [Array<Integer>] Source node ids

### `in_timeframe(start_time, end_time)` <a id="method-i-in_timeframe"></a> <a id="in_timeframe-instance_method"></a>
Nodes whose event span [occurred_at, occurred_until] overlaps the range

### `mentioning(entities)` <a id="method-i-mentioning"></a> <a id="mentioning-instance_method"></a>
Nodes mentioning any of the given entities, under any name: each entity's
whole family (itself and everything merged into it) counts
- **`@param`** `entities` [Entity, Integer, Array<Entity, Integer>] entities or their ids

### `missing_ids(ids)` <a id="method-i-missing_ids"></a> <a id="missing_ids-instance_method"></a>
The given ids with no node in this dataset

### `nearest_neighbors(column, query_embedding, distance: "cosine")` <a id="method-i-nearest_neighbors"></a> <a id="nearest_neighbors-instance_method"></a>
Find nearest neighbors by vector similarity
- **`@param`** `column` [Symbol] Column containing the embedding (typically :embedding)
- **`@param`** `query_embedding` [Array<Numeric>] Query vector to find neighbors for
- **`@param`** `distance` [String] Distance metric ("cosine", "euclidean", "inner_product")
- **`@return`** [Sequel::Dataset] Dataset ordered by distance with neighbor_distance column

### `non_propositions()` <a id="method-i-non_propositions"></a> <a id="non_propositions-instance_method"></a>
Not documented.

### `not_extracted_propositions()` <a id="method-i-not_extracted_propositions"></a> <a id="not_extracted_propositions-instance_method"></a>
Every node but those the propositions job stored

### `proposition_source_ids()` <a id="method-i-proposition_source_ids"></a> <a id="proposition_source_ids-instance_method"></a>
Ids of the nodes the propositions in this dataset were extracted from
- **`@return`** [Array<Integer>] distinct derived_from targets

### `propositions()` <a id="method-i-propositions"></a> <a id="propositions-instance_method"></a>
Proposition scopes: a proposition is an extracted node that is not a file
chunk

### `recent()` <a id="method-i-recent"></a> <a id="recent-instance_method"></a>
Not documented.

### `unretired()` <a id="method-i-unretired"></a> <a id="unretired-instance_method"></a>
Nodes with no history link retiring them (a plain forget, not a supersede,
merge or archive)

### `with_deleted()` <a id="method-i-with_deleted"></a> <a id="with_deleted-instance_method"></a>
Not documented.

### `with_embeddings()` <a id="method-i-with_embeddings"></a> <a id="with_embeddings-instance_method"></a>
Not documented.

### `with_ids(ids)` <a id="method-i-with_ids"></a> <a id="with_ids-instance_method"></a>
Nodes with any of the given ids

### `with_status(*statuses)` <a id="method-i-with_status"></a> <a id="with_status-instance_method"></a>
Nodes with any of the given epistemic statuses (see HTM::Epistemics::STATUSES)

### `with_tags()` <a id="method-i-with_tags"></a> <a id="with_tags-instance_method"></a>
Nodes with at least one active (not soft-deleted) tag link
