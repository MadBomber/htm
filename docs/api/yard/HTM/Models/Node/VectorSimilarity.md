# Module HTM::Models::Node::VectorSimilarity <a id="module-HTM-Models-Node-VectorSimilarity"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/models/node.rb |

Vector similarity over a node's embedding

## Public Instance Methods
### `embedding_array()` <a id="method-i-embedding_array"></a> <a id="embedding_array-instance_method"></a>
Get embedding as an Array (handles both String and Array storage) Note: The
`embedding` getter already returns Array, this is an alias for compatibility
- **`@return`** [Array<Float>, nil] The embedding vector as an array

### `nearest_neighbors(limit: 10, distance: "cosine")` <a id="method-i-nearest_neighbors"></a> <a id="nearest_neighbors-instance_method"></a>
Find nearest neighbors to this node's embedding
- **`@param`** `limit` [Integer] number of neighbors to return (default: 10)
- **`@param`** `distance` [String] distance metric ("cosine" (default), "euclidean", "inner_product")
- **`@return`** [Array<Node>] ordered by distance (closest first)

### `neighbor_distance()` <a id="method-i-neighbor_distance"></a> <a id="neighbor_distance-instance_method"></a>
Accessor for neighbor_distance, the column both nearest_neighbors methods add
to the SELECT

### `similarity_to(other)` <a id="method-i-similarity_to"></a> <a id="similarity_to-instance_method"></a>
Calculate cosine similarity to another embedding or node
- **`@param`** `other` [Array, Node] query embedding vector or another Node
- **`@return`** [Float] similarity score (0.0 to 1.0, higher is more similar)
