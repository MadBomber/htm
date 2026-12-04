# Class HTM::Models::Tag <a id="class-HTM-Models-Tag"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/models/tag.rb |

Tag model - represents unique tag names Tags have a many-to-many relationship
with nodes through node_tags

## Constants
### `TAG_FORMAT` <a id="constant-TAG_FORMAT"></a> <a id="TAG_FORMAT-constant"></a>
Tag name format regex

## Public Class Methods
### `exists?(conditions = {})` <a id="method-c-exists-3F"></a> <a id="exists?-class_method"></a>
Check if a tag exists with the given conditions
- **`@param`** `conditions` [Hash] Conditions to check
- **`@return`** [Boolean] true if a matching tag exists

### `expand_hierarchy(tag_name)` <a id="method-c-expand_hierarchy"></a> <a id="expand_hierarchy-class_method"></a>
Expand a hierarchical tag name into all ancestor paths
- **`@param`** `tag_name` [String] Hierarchical tag (e.g., "a:b:c:d")
- **`@return`** [Array<String>] All paths from root to leaf

### `find_by_topic_prefix(prefix)` <a id="method-c-find_by_topic_prefix"></a> <a id="find_by_topic_prefix-class_method"></a>
Find tags with a given prefix (hierarchical query)
- **`@param`** `prefix` [String] Tag prefix to match (e.g., "database" matches "database:postgresql")
- **`@return`** [Sequel::Dataset] Tags matching the prefix

### `find_or_create_by_name(name)` <a id="method-c-find_or_create_by_name"></a> <a id="find_or_create_by_name-class_method"></a>
Find or create a tag by name

A soft-deleted tag with this name is restored rather than inserted again,
since the unique index on name still covers deleted rows.
- **`@param`** `name` [String] Hierarchical tag name (e.g., "database:postgresql")
- **`@return`** [Tag] The found, restored or created tag

### `find_or_create_with_ancestors(name)` <a id="method-c-find_or_create_with_ancestors"></a> <a id="find_or_create_with_ancestors-class_method"></a>
Find or create a tag and all its ancestor tags
- **`@param`** `name` [String] Hierarchical tag name (e.g., "database:postgresql:extensions")
- **`@return`** [Array<Tag>] All created/found tags from root to leaf

### `popular_tags(limit = 10)` <a id="method-c-popular_tags"></a> <a id="popular_tags-class_method"></a>
Get the most frequently used tags
- **`@param`** `limit` [Integer] Maximum number of tags to return (default: 10)
- **`@return`** [Array<Tag>] Tags with usage_count attribute

### `tag_tree(dataset)` <a id="method-c-tag_tree"></a> <a id="tag_tree-class_method"></a>
- **`@param`** `dataset` [Sequel::Dataset] Tags to include
- **`@return`** [HTM::TagTree] Hierarchy of the tag names in dataset

### `tree(dataset = self.dataset)` <a id="method-c-tree"></a> <a id="tree-class_method"></a>
Returns a nested hash tree structure of the tags in `dataset`
- **`@param`** `dataset` [Sequel::Dataset] Tags to include (default: every active tag)
- **`@return`** [Hash] Nested hash representing the tag hierarchy

### `tree_mermaid(direction: 'TD', dataset: self.dataset)` <a id="method-c-tree_mermaid"></a> <a id="tree_mermaid-class_method"></a>
Returns a Mermaid flowchart representation of the tag tree
- **`@param`** `direction` [String] Flow direction: 'TD' (top-down), 'LR' (left-right), 'BT', 'RL'
- **`@param`** `dataset` [Sequel::Dataset] Tags to include (default: every active tag)
- **`@return`** [String] Mermaid flowchart syntax

### `tree_string(dataset = self.dataset)` <a id="method-c-tree_string"></a> <a id="tree_string-class_method"></a>
Returns a formatted string representation of the tag tree
- **`@param`** `dataset` [Sequel::Dataset] Tags to include (default: every active tag)
- **`@return`** [String] Formatted tree string

### `tree_svg(title: 'HTM Tag Hierarchy', dataset: self.dataset)` <a id="method-c-tree_svg"></a> <a id="tree_svg-class_method"></a>
Returns an SVG representation of the tag tree
- **`@param`** `title` [String] Optional title for the SVG
- **`@param`** `dataset` [Sequel::Dataset] Tags to include (default: every active tag)
- **`@return`** [String] SVG markup

## Public Instance Methods
### `before_create()` <a id="method-i-before_create"></a> <a id="before_create-instance_method"></a>
Hooks

### `deleted?()` <a id="method-i-deleted-3F"></a> <a id="deleted?-instance_method"></a>
Check if tag is soft-deleted
- **`@return`** [Boolean] true if deleted_at is set

### `depth()` <a id="method-i-depth"></a> <a id="depth-instance_method"></a>
Get the depth (number of levels) of this tag
- **`@return`** [Integer] Number of hierarchy levels

### `hierarchical?()` <a id="method-i-hierarchical-3F"></a> <a id="hierarchical?-instance_method"></a>
Check if this tag is hierarchical (has child levels)
- **`@return`** [Boolean] True if tag contains colons (hierarchy separators)

### `restore!()` <a id="method-i-restore-21"></a> <a id="restore!-instance_method"></a>
Restore a soft-deleted tag
- **`@return`** [Boolean] true if restored successfully

### `root_topic()` <a id="method-i-root_topic"></a> <a id="root_topic-instance_method"></a>
Get the root (top-level) topic of this tag
- **`@return`** [String] The first segment of the hierarchical tag

### `soft_delete!()` <a id="method-i-soft_delete-21"></a> <a id="soft_delete!-instance_method"></a>
Soft delete - mark tag as deleted without removing from database
- **`@return`** [Boolean] true if soft deleted successfully

### `topic_levels()` <a id="method-i-topic_levels"></a> <a id="topic_levels-instance_method"></a>
Get all hierarchy levels of this tag
- **`@return`** [Array<String>] Array of topic segments

### `usage_count()` <a id="method-i-usage_count"></a> <a id="usage_count-instance_method"></a>
Get the number of nodes using this tag
- **`@return`** [Integer] Count of nodes with this tag

### `validate()` <a id="method-i-validate"></a> <a id="validate-instance_method"></a>
Validations
