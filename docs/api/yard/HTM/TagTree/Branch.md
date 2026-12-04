# Class HTM::TagTree::Branch <a id="class-HTM-TagTree-Branch"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/tag_tree.rb |

One tag in the tree. Branches are listed depth-first with siblings in name
order; index is the position in that list.

ancestor_last_flags holds, for each ancestor from the root down, whether it is
the last of its siblings (this decides the text-tree guide lines).

## Attributes
### `ancestor_last_flags` [R] <a id="attribute-i-ancestor_last_flags"></a> <a id="ancestor_last_flags-instance_method"></a>
Returns the value of attribute ancestor_last_flags
- **`@return`** [Object] the current value of ancestor_last_flags

### `depth` [R] <a id="attribute-i-depth"></a> <a id="depth-instance_method"></a>
Returns the value of attribute depth
- **`@return`** [Object] the current value of depth

### `index` [R] <a id="attribute-i-index"></a> <a id="index-instance_method"></a>
Returns the value of attribute index
- **`@return`** [Object] the current value of index

### `label` [R] <a id="attribute-i-label"></a> <a id="label-instance_method"></a>
Returns the value of attribute label
- **`@return`** [Object] the current value of label

### `parent_index` [R] <a id="attribute-i-parent_index"></a> <a id="parent_index-instance_method"></a>
Returns the value of attribute parent_index
- **`@return`** [Object] the current value of parent_index

## Public Instance Methods
### `mermaid_id()` <a id="method-i-mermaid_id"></a> <a id="mermaid_id-instance_method"></a>
- **`@return`** [String] Mermaid node id

### `mermaid_lines()` <a id="method-i-mermaid_lines"></a> <a id="mermaid_lines-instance_method"></a>
- **`@return`** [Array<String>] Mermaid node line, plus the edge from the parent

### `text_line()` <a id="method-i-text_line"></a> <a id="text_line-instance_method"></a>
- **`@return`** [String] Line in the plain-text tree
