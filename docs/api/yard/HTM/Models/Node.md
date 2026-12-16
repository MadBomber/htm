# Class HTM::Models::Node <a id="class-HTM-Models-Node"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Includes** | [HTM::Models::Node::SoftDeletion](Node/SoftDeletion.md), [HTM::Models::Node::VectorSimilarity](Node/VectorSimilarity.md) |
| **Defined in** | lib/htm/models/node.rb |

Node model - represents a memory node (conversation message)

Nodes are globally unique by content (via content_hash) and can be linked to
multiple robots through the robot_nodes join table.

## Constants
### `DISTANCE_OPERATORS` <a id="constant-DISTANCE_OPERATORS"></a> <a id="DISTANCE_OPERATORS-constant"></a>
pgvector distance operators by metric name; anything else is cosine (<=>)

### `ID` <a id="constant-ID"></a> <a id="ID-constant"></a>
nodes.id, qualified so it stays unambiguous in joins

## Public Class Methods
### `create_proposition(text, source:, robot_id:, speaker: nil)` <a id="method-c-create_proposition"></a> <a id="create_proposition-class_method"></a>
Stores `text` as a proposition extracted from `source`: an extracted node that
takes the source's event time (unless the text states its own), rests
derived_from on the source and is linked to robot `robot_id`. Embedding and
tags are left to the caller.
- **`@param`** `text` [String] the proposition
- **`@param`** `source` [Node] the node it was extracted from
- **`@param`** `robot_id` [Integer] the robot it is linked to
- **`@param`** `speaker` [String, nil] who said it, stored as metadata.speaker
- **`@return`** [Node] the new proposition node

### `find_by_content(content)` <a id="method-c-find_by_content"></a> <a id="find_by_content-class_method"></a>
Find a node by content hash, or return nil
- **`@param`** `content` [String] The content to search for
- **`@return`** [Node, nil] The existing node or nil

### `generate_content_hash(content)` <a id="method-c-generate_content_hash"></a> <a id="generate_content_hash-class_method"></a>
Generate SHA-256 hash for content
- **`@param`** `content` [String] Content to hash
- **`@return`** [String] 64-character hex hash

### `proposition_metadata(speaker)` <a id="method-c-proposition_metadata"></a> <a id="proposition_metadata-class_method"></a>
The metadata column of a new proposition
- **`@param`** `speaker` [String, nil] who said it
- **`@return`** [Hash] metadata: with the speaker, or no columns without one

### `purge_deleted(older_than:)` <a id="method-c-purge_deleted"></a> <a id="purge_deleted-class_method"></a>
Permanently delete all soft-deleted nodes older than the specified time
- **`@param`** `older_than` [Time] Delete nodes soft-deleted before this time
- **`@return`** [Integer] Number of nodes permanently deleted

### `soft_delete_chunks(ids)` <a id="method-c-soft_delete_chunks"></a> <a id="soft_delete_chunks-class_method"></a>
Soft delete file chunk nodes and the propositions extracted from them, with
their robot_nodes and node_tags. Everything gets the same deleted_at, so
Node#restore! on a chunk revives its propositions
- **`@param`** `ids` [Array<Integer>] Chunk node ids
- **`@return`** [Integer] Number of chunks soft-deleted

## Public Instance Methods
### `add_tags(tag_names)` <a id="method-i-add_tags"></a> <a id="add_tags-instance_method"></a>
Add tags to this node, creating the tags that don't exist. Only the most
specific names are linked, never their ancestors.
- **`@param`** `tag_names` [Array<String>, String] Tag name(s) to add
- **`@return`** [void]

### `attributes()` <a id="method-i-attributes"></a> <a id="attributes-instance_method"></a>
Convert to hash (for compatibility with existing code)
- **`@return`** [Hash] Hash representation of the node

### `before_create()` <a id="method-i-before_create"></a> <a id="before_create-instance_method"></a>
Not documented.

### `before_save()` <a id="method-i-before_save"></a> <a id="before_save-instance_method"></a>
Not documented.

### `before_validation()` <a id="method-i-before_validation"></a> <a id="before_validation-instance_method"></a>
Hooks

### `deleted?()` <a id="method-i-deleted-3F"></a> <a id="deleted?-instance_method"></a>
Check if node is soft-deleted
- **`@return`** [Boolean] true if deleted_at is set

### `embedding()` <a id="method-i-embedding"></a> <a id="embedding-instance_method"></a>
Override embedding getter to return a dense Array instead of String pgvector
returns sparsevec text "{1:0.1,2:0.2,...}/2000"; zeros are restored up to
embedding_dimension (or the last non-zero position)

### `embedding_array()` <a id="method-i-embedding_array"></a> <a id="embedding_array-instance_method"></a>
Get embedding as an Array (handles both String and Array storage) Note: The
`embedding` getter already returns Array, this is an alias for compatibility
- **`@return`** [Array<Float>, nil] The embedding vector as an array

### `entities()` <a id="method-i-entities"></a> <a id="entities-instance_method"></a>
The entities this node mentions, each resolved to the entity that stands for
it now (merged entities give their canonical entity)
- **`@return`** [Array<HTM::Models::Entity>] distinct, ordered by name

### `extracted_proposition?()` <a id="method-i-extracted_proposition-3F"></a> <a id="extracted_proposition?-instance_method"></a>
Check if the propositions job stored this node (it carries a derived_from link
made by that job). Unlike #proposition?, false for a node merely remembered
with status extracted.
- **`@return`** [Boolean]

### `nearest_neighbors(limit: 10, distance: "cosine")` <a id="method-i-nearest_neighbors"></a> <a id="nearest_neighbors-instance_method"></a>
Find nearest neighbors to this node's embedding
- **`@param`** `limit` [Integer] number of neighbors to return (default: 10)
- **`@param`** `distance` [String] distance metric ("cosine" (default), "euclidean", "inner_product")
- **`@return`** [Array<Node>] ordered by distance (closest first)

### `neighbor_distance()` <a id="method-i-neighbor_distance"></a> <a id="neighbor_distance-instance_method"></a>
Accessor for neighbor_distance, the column both nearest_neighbors methods add
to the SELECT

### `proposition?()` <a id="method-i-proposition-3F"></a> <a id="proposition?-instance_method"></a>
Check if node is a proposition (an atomic fact extracted from another node)
- **`@return`** [Boolean] true for an extracted node that is not a file chunk

### `record_restatement!()` <a id="method-i-record_restatement-21"></a> <a id="record_restatement!-instance_method"></a>
Counts one more statement of this memory (restated_count), without touching
updated_at. The increment is done in SQL, so concurrent restatements are all
counted.
- **`@return`** [Node] self, with the new count

### `remove_tag(tag_name)` <a id="method-i-remove_tag"></a> <a id="remove_tag-instance_method"></a>
Remove a tag from this node
- **`@param`** `tag_name` [String] Tag name to remove
- **`@return`** [void]

### `restate!()` <a id="method-i-restate-21"></a> <a id="restate!-instance_method"></a>
Records that the memory was stated again: touches updated_at and counts the
restatement (see #record_restatement!)
- **`@return`** [Node] self, with the new count

### `restore!()` <a id="method-i-restore-21"></a> <a id="restore!-instance_method"></a>
Restore a soft-deleted node, with its robot_nodes, node_tags and the
propositions soft-deleted along with it (same deleted_at)
- **`@raise`** [HTM::ValidationError] when an active node already holds the same content
- **`@return`** [Boolean] true if restored successfully

### `similarity_to(other)` <a id="method-i-similarity_to"></a> <a id="similarity_to-instance_method"></a>
Calculate cosine similarity to another embedding or node
- **`@param`** `other` [Array, Node] query embedding vector or another Node
- **`@return`** [Float] similarity score (0.0 to 1.0, higher is more similar)

### `soft_delete!()` <a id="method-i-soft_delete-21"></a> <a id="soft_delete!-instance_method"></a>
Soft delete - mark node as deleted without removing from database
- **`@return`** [Boolean] true if soft deleted successfully

### `tag_names()` <a id="method-i-tag_names"></a> <a id="tag_names-instance_method"></a>
Get all tag names associated with this node
- **`@return`** [Array<String>] Array of hierarchical tag names

### `to_hash()` <a id="method-i-to_hash"></a> <a id="to_hash-instance_method"></a>
Also known as: [`attributes`](#method-i-attributes)

Convert to hash (for compatibility with existing code)
- **`@return`** [Hash] Hash representation of the node

### `validate()` <a id="method-i-validate"></a> <a id="validate-instance_method"></a>
Validations
