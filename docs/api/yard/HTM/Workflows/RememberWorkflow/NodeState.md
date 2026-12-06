# Class HTM::Workflows::RememberWorkflow::NodeState <a id="class-HTM-Workflows-RememberWorkflow-NodeState"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/workflows/remember_workflow.rb |

A remembered node and the enrichment steps it goes through

## Constants
### `CONTEXT_KEYS` <a id="constant-CONTEXT_KEYS"></a> <a id="CONTEXT_KEYS-constant"></a>
Not documented.

## Attributes
### `content` [R] <a id="attribute-i-content"></a> <a id="content-instance_method"></a>
Returns the value of attribute content
- **`@return`** [Object] the current value of content

### `htm` [R] <a id="attribute-i-htm"></a> <a id="htm-instance_method"></a>
Returns the value of attribute htm
- **`@return`** [Object] the current value of htm

### `is_new` [R] <a id="attribute-i-is_new"></a> <a id="is_new-instance_method"></a>
Returns the value of attribute is_new
- **`@return`** [Object] the current value of is_new

### `metadata` [R] <a id="attribute-i-metadata"></a> <a id="metadata-instance_method"></a>
Returns the value of attribute metadata
- **`@return`** [Object] the current value of metadata

### `node_id` [R] <a id="attribute-i-node_id"></a> <a id="node_id-instance_method"></a>
Returns the value of attribute node_id
- **`@return`** [Object] the current value of node_id

### `robot_id` [R] <a id="attribute-i-robot_id"></a> <a id="robot_id-instance_method"></a>
Returns the value of attribute robot_id
- **`@return`** [Object] the current value of robot_id

### `robot_node` [R] <a id="attribute-i-robot_node"></a> <a id="robot_node-instance_method"></a>
Returns the value of attribute robot_node
- **`@return`** [Object] the current value of robot_node

### `status` [R] <a id="attribute-i-status"></a> <a id="status-instance_method"></a>
Returns the value of attribute status
- **`@return`** [Object] the current value of status

### `tags` [R] <a id="attribute-i-tags"></a> <a id="tags-instance_method"></a>
Returns the value of attribute tags
- **`@return`** [Object] the current value of tags

### `token_count` [R] <a id="attribute-i-token_count"></a> <a id="token_count-instance_method"></a>
Returns the value of attribute token_count
- **`@return`** [Object] the current value of token_count

## Public Class Methods
### `from(result)` <a id="method-c-from"></a> <a id="from-class_method"></a>
- **`@param`** `result` [SimpleFlow::Result] a result past the save_node step
- **`@return`** [NodeState]

## Public Instance Methods
### `finalize()` <a id="method-i-finalize"></a> <a id="finalize-instance_method"></a>
Put the node in working memory (evicting if needed) and record activity

### `generate_embedding()` <a id="method-i-generate_embedding"></a> <a id="generate_embedding-instance_method"></a>
Generate the embedding of a new node

### `generate_entities()` <a id="method-i-generate_entities"></a> <a id="generate_entities-instance_method"></a>
Find the entities a new node (a file chunk included) mentions, when enabled

### `generate_propositions()` <a id="method-i-generate_propositions"></a> <a id="generate_propositions-instance_method"></a>
Extract propositions from a new node (a file chunk included), when enabled

### `generate_tags()` <a id="method-i-generate_tags"></a> <a id="generate_tags-instance_method"></a>
Link the manual tags, then extract tags for a new node; an existing node only
gets the manual tags
