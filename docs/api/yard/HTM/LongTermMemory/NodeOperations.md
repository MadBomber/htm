# Module HTM::LongTermMemory::NodeOperations <a id="module-HTM-LongTermMemory-NodeOperations"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/long_term_memory/node_operations.rb |

Node CRUD operations for LongTermMemory

Handles creating, reading, updating, and deleting memory nodes with:
*   Content deduplication via SHA-256 hash
*   Soft delete restoration on duplicate content
*   Robot-node linking with remember tracking
*   Bulk access tracking, and the restated count of repeated content

## Public Instance Methods
### `accessed(rows)` <a id="method-i-accessed"></a> <a id="accessed-instance_method"></a>
Record an access for each row a search returns

Every public search (search, search_fulltext, search_hybrid,
search_with_relevance, search_by_tags) ends here, outside its cache block: a
result served from the cache is an access too, and only the rows returned are
counted. The rows carry the counts read before this access.
- **`@param`** `rows` [Array<Hash>] search result rows with an 'id' key
- **`@return`** [Array<Hash>] the rows

### `add(content:, robot_id:, token_count: 0, embedding: nil, metadata: {}, event_time: {}, epistemic_status: 'asserted', confidence: nil)` <a id="method-i-add"></a> <a id="add-instance_method"></a>
Add a node to long-term memory (with deduplication)

If an active node holds the same content (by content_hash), links the robot to
it and adds one to the node's restated_count. A forgotten node with the same
content is restored and reused, unless a supersede, merge or archive retired
it: that state is history, so stating it again creates a new node (A, not A,
A).
- **`@param`** `content` [String] Conversation message/utterance
- **`@param`** `token_count` [Integer] Token count
- **`@param`** `robot_id` [Integer] Robot identifier
- **`@param`** `embedding` [Array<Float>, nil] Pre-generated embedding vector
- **`@param`** `metadata` [Hash] Flexible metadata for the node (default: {})
- **`@param`** `event_time` [Hash] event-time columns for a new node (occurred_at:,
occurred_until:, valid_from:, valid_until:, time_source:; see
HTM::EventTime.for_content). Ignored when the content is already stored.
- **`@param`** `epistemic_status` [String] how the content is known (HTM::Epistemics::STATUSES);
ignored when the content is already stored
- **`@param`** `confidence` [Float, nil] confidence from 0 to 1; ignored when already stored
- **`@raise`** [ArgumentError] If metadata is not a Hash
- **`@return`** [Hash] { node_id:, is_new:, robot_node: }

### `delete(node_id)` <a id="method-i-delete"></a> <a id="delete-instance_method"></a>
Delete a node
- **`@param`** `node_id` [Integer] Node database ID
- **`@return`** [void]

### `exists?(node_id)` <a id="method-i-exists-3F"></a> <a id="exists?-instance_method"></a>
Check if a node exists
- **`@param`** `node_id` [Integer] Node database ID
- **`@return`** [Boolean] True if node exists

### `link_robot_to_node(robot_id:, node:)` <a id="method-i-link_robot_to_node"></a> <a id="link_robot_to_node-instance_method"></a>
Link a robot to a node (create or update robot_node record)

An existing link records that the robot remembered the node again; a new link
starts outside working memory.
- **`@param`** `robot_id` [Integer] Robot ID
- **`@param`** `node` [HTM::Models::Node] Node to link
- **`@return`** [HTM::Models::RobotNode] The robot_node link record

### `mark_evicted(robot_id:, node_ids:)` <a id="method-i-mark_evicted"></a> <a id="mark_evicted-instance_method"></a>
Mark nodes as evicted from working memory

Sets working_memory = false on the robot_nodes join table for the specified
robot and node IDs.
- **`@param`** `robot_id` [Integer] Robot ID whose working memory is being evicted
- **`@param`** `node_ids` [Array<Integer>] Node IDs to mark as evicted
- **`@return`** [void]

### `retrieve(node_id)` <a id="method-i-retrieve"></a> <a id="retrieve-instance_method"></a>
Retrieve a node by ID

Automatically tracks access by incrementing access_count and updating
last_accessed. Uses a single UPDATE query instead of separate increment! and
touch calls.
- **`@param`** `node_id` [Integer] Node database ID
- **`@return`** [Hash, nil] Node data or nil

### `reusable_node(content_hash)` <a id="method-i-reusable_node"></a> <a id="reusable_node-instance_method"></a>
The active node holding this content, else the newest plainly forgotten one
(not retired by a history link)
- **`@param`** `content_hash` [String]
- **`@return`** [HTM::Models::Node, nil]

### `track_access(node_ids)` <a id="method-i-track_access"></a> <a id="track_access-instance_method"></a>
Track access for multiple nodes (bulk operation)

Updates access_count and last_accessed for all nodes in the array with one
UPDATE. It goes around the model, so updated_at stays as it is: the robot
teams read updated_at as "the content changed".
- **`@param`** `node_ids` [Array<Integer>] Node IDs that were accessed
- **`@return`** [void]

### `update_last_accessed(node_id)` <a id="method-i-update_last_accessed"></a> <a id="update_last_accessed-instance_method"></a>
Update last_accessed timestamp, without touching updated_at (an access is not
a change to the memory)
- **`@param`** `node_id` [Integer] Node database ID
- **`@return`** [void]
