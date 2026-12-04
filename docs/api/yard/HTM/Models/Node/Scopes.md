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

### `deleted()` <a id="method-i-deleted"></a> <a id="deleted-instance_method"></a>
Soft delete scopes

### `deleted_before(time)` <a id="method-i-deleted_before"></a> <a id="deleted_before-instance_method"></a>
Not documented.

### `from_source(source_id)` <a id="method-i-from_source"></a> <a id="from_source-instance_method"></a>
Not documented.

### `in_timeframe(start_time, end_time)` <a id="method-i-in_timeframe"></a> <a id="in_timeframe-instance_method"></a>
Not documented.

### `nearest_neighbors(column, query_embedding, distance: "cosine")` <a id="method-i-nearest_neighbors"></a> <a id="nearest_neighbors-instance_method"></a>
Find nearest neighbors by vector similarity
- **`@param`** `column` [Symbol] Column containing the embedding (typically :embedding)
- **`@param`** `query_embedding` [Array<Numeric>] Query vector to find neighbors for
- **`@param`** `distance` [String] Distance metric ("cosine", "euclidean", "inner_product")
- **`@return`** [Sequel::Dataset] Dataset ordered by distance with neighbor_distance column

### `non_propositions()` <a id="method-i-non_propositions"></a> <a id="non_propositions-instance_method"></a>
Not documented.

### `proposition_source_ids()` <a id="method-i-proposition_source_ids"></a> <a id="proposition_source_ids-instance_method"></a>
Ids of the nodes the propositions in this dataset were extracted from
- **`@return`** [Array<Integer>] distinct metadata.source_node_id values

### `propositions()` <a id="method-i-propositions"></a> <a id="propositions-instance_method"></a>
Proposition scopes

### `recent()` <a id="method-i-recent"></a> <a id="recent-instance_method"></a>
Not documented.

### `with_deleted()` <a id="method-i-with_deleted"></a> <a id="with_deleted-instance_method"></a>
Not documented.

### `with_embeddings()` <a id="method-i-with_embeddings"></a> <a id="with_embeddings-instance_method"></a>
Not documented.

### `with_tags()` <a id="method-i-with_tags"></a> <a id="with_tags-instance_method"></a>
Nodes with at least one active (not soft-deleted) tag link
