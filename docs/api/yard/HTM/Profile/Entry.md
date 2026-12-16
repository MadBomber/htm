# Class HTM::Profile::Entry <a id="class-HTM-Profile-Entry"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/profile.rb |

One entry as read: the stored row, the sources among source_node_ids that no
longer count (forgotten_source_ids) and its status

## Attributes
### `content` [R] <a id="attribute-i-content"></a> <a id="content-instance_method"></a>
Returns the value of attribute content
- **`@return`** [Object] the current value of content

### `created_at` [R] <a id="attribute-i-created_at"></a> <a id="created_at-instance_method"></a>
Returns the value of attribute created_at
- **`@return`** [Object] the current value of created_at

### `entity_id` [R] <a id="attribute-i-entity_id"></a> <a id="entity_id-instance_method"></a>
Returns the value of attribute entity_id
- **`@return`** [Object] the current value of entity_id

### `forgotten_source_ids` [R] <a id="attribute-i-forgotten_source_ids"></a> <a id="forgotten_source_ids-instance_method"></a>
Returns the value of attribute forgotten_source_ids
- **`@return`** [Object] the current value of forgotten_source_ids

### `id` [R] <a id="attribute-i-id"></a> <a id="id-instance_method"></a>
Returns the value of attribute id
- **`@return`** [Object] the current value of id

### `kind` [R] <a id="attribute-i-kind"></a> <a id="kind-instance_method"></a>
Returns the value of attribute kind
- **`@return`** [Object] the current value of kind

### `robot_id` [R] <a id="attribute-i-robot_id"></a> <a id="robot_id-instance_method"></a>
Returns the value of attribute robot_id
- **`@return`** [Object] the current value of robot_id

### `source_node_ids` [R] <a id="attribute-i-source_node_ids"></a> <a id="source_node_ids-instance_method"></a>
Returns the value of attribute source_node_ids
- **`@return`** [Object] the current value of source_node_ids

### `status` [R] <a id="attribute-i-status"></a> <a id="status-instance_method"></a>
Returns the value of attribute status
- **`@return`** [Object] the current value of status

### `updated_at` [R] <a id="attribute-i-updated_at"></a> <a id="updated_at-instance_method"></a>
Returns the value of attribute updated_at
- **`@return`** [Object] the current value of updated_at

## Public Class Methods
### `of(record, status:, live:)` <a id="method-c-of"></a> <a id="of-class_method"></a>
- **`@param`** `record` [HTM::Models::ProfileEntry]
- **`@param`** `status` [Symbol] see HTM::Profile
- **`@param`** `live` [Array<Integer>] the source nodes that still count
- **`@return`** [Entry]

## Public Instance Methods
### `active?()` <a id="method-i-active-3F"></a> <a id="active?-instance_method"></a>
- **`@return`** [Boolean] whether the entry is part of the context

### `line()` <a id="method-i-line"></a> <a id="line-instance_method"></a>
- **`@return`** [String] the entry as a context shows it: "- IDENTITY: Maria Okafor is ..."
