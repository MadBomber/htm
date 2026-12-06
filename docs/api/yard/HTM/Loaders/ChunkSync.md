# Class HTM::Loaders::ChunkSync <a id="class-HTM-Loaders-ChunkSync"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/loaders/chunk_sync.rb |

Syncs a file's chunks into long-term memory for one file source

Chunks whose content is already stored for the source are refreshed in place
(position, cursor, undeleted), new chunks become nodes through HTM#remember,
and nodes whose chunk left the file are soft-deleted.

**`@example`**
```ruby
ChunkSync.new(htm, source).call(chunker.chunk_with_metadata(body))
# => { chunks_created: 2, chunks_updated: 1, chunks_deleted: 0 }
```

## Public Class Methods
### `chunk_changes(node, chunk)` <a id="method-c-chunk_changes"></a> <a id="chunk_changes-class_method"></a>
Column changes that bring a stored chunk node up to date
- **`@param`** `node` [HTM::Models::Node] node already holding the chunk
- **`@param`** `chunk` [Chunk] the chunk as it is now in the file
- **`@return`** [Hash] changes to apply (empty when the node is current)

### `chunk_metadata(cursor)` <a id="method-c-chunk_metadata"></a> <a id="chunk_metadata-class_method"></a>
A new chunk node's metadata: its cursor only (the file path is on the source,
not duplicated here)
- **`@param`** `cursor` [Integer, nil] character offset in the original file
- **`@return`** [Hash]

### `existing_chunks(source_id)` <a id="method-c-existing_chunks"></a> <a id="existing_chunks-class_method"></a>
Nodes already loaded from a source, by content hash
- **`@param`** `source_id` [Integer, nil] the file source's id (nil when unsaved)
- **`@return`** [Hash{String => HTM::Models::Node}] including soft-deleted
nodes; an active node wins over a deleted one with the same hash

### `refresh(node, chunk)` <a id="method-c-refresh"></a> <a id="refresh-class_method"></a>
Bring a stored chunk node up to date. A new cursor is merged into the metadata
the database holds now, not written back with the metadata the sync read
earlier: stamps written since then (metadata.enrichment,
metadata.robot_review) stay.
- **`@param`** `node` [HTM::Models::Node] node already holding the chunk
- **`@param`** `chunk` [Chunk] the chunk as it is now in the file
- **`@return`** [Hash] the changes applied (empty when the node was current)

### `store_columns(node, columns)` <a id="method-c-store_columns"></a> <a id="store_columns-class_method"></a>
Write column changes to a stored chunk node, restoring it first when they
undelete it
- **`@param`** `node` [HTM::Models::Node]
- **`@param`** `columns` [Hash] chunk_position: and/or deleted_at:
- **`@return`** [void]

### `store_cursor(node_id, cursor)` <a id="method-c-store_cursor"></a> <a id="store_cursor-class_method"></a>
Set a stored node's cursor, leaving the rest of its metadata as the database
has it
- **`@param`** `node_id` [Integer]
- **`@param`** `cursor` [Integer, nil] character offset in the original file
- **`@return`** [Integer] rows updated

### `with_cursor(metadata, cursor)` <a id="method-c-with_cursor"></a> <a id="with_cursor-class_method"></a>
Node metadata with a chunk cursor merged in
- **`@param`** `metadata` [Hash, nil] current node metadata
- **`@param`** `cursor` [Integer] Character offset in original file
- **`@return`** [Hash]

## Public Instance Methods
### `call(chunks)` <a id="method-i-call"></a> <a id="call-instance_method"></a>
Sync the chunks
- **`@param`** `chunks` [Array<Hash>] New chunks with :text and :cursor keys
- **`@return`** [Hash] :chunks_created, :chunks_updated and :chunks_deleted counts

### `initialize(htm, source, file_time: {})` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `htm` [HTM] memory that stores new chunks
- **`@param`** `source` [HTM::Models::FileSource] the file the chunks came from
- **`@param`** `file_time` [Hash] occurred_at: and time_source: for new chunks
that state no time of their own (the frontmatter date or file mtime)
- **`@return`** [ChunkSync] a new instance of ChunkSync
