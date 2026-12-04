# Class HTM::TagTree <a id="class-HTM-TagTree"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/tag_tree.rb |

The hierarchy of colon-separated tag names ("database:postgresql") as a nested
Hash, with plain-text, Mermaid and SVG renderings. Backs
HTM::Models::Tag.tree, .tree_string, .tree_mermaid and .tree_svg.

**`@example`**
```ruby
tree = HTM::TagTree.from_names(%w[ai ai:llm database])
tree.to_h     # => { "ai" => { "llm" => {} }, "database" => {} }
tree.to_text  # => "+-- ai\n|   +-- llm\n+-- database\n"
```

## Public Class Methods
### `collect_branches(level, parent, last_flags, branches)` <a id="method-c-collect_branches"></a> <a id="collect_branches-class_method"></a>
Appends the branches under one level of the nested Hash, depth-first
- **`@param`** `level` [Hash] Nested Hash for this level
- **`@param`** `parent` [Branch, nil] Branch that owns this level (nil at the root)
- **`@param`** `last_flags` [Array<Boolean>] Last-sibling flags of parent's lineage
- **`@param`** `branches` [Array<Branch>] Accumulator
- **`@return`** [Array<Branch>] branches

### `from_names(names)` <a id="method-c-from_names"></a> <a id="from_names-class_method"></a>
Builds a tree from tag names
- **`@param`** `names` [Enumerable<String>] Hierarchical tag names
- **`@return`** [TagTree]

### `insert(root, parts)` <a id="method-c-insert"></a> <a id="insert-class_method"></a>
Adds a path of name segments to a nested Hash
- **`@param`** `root` [Hash] Nested Hash to add to
- **`@param`** `parts` [Array<String>] Segments of one tag name
- **`@return`** [Hash] The Hash for the last segment

## Public Instance Methods
### `branches()` <a id="method-i-branches"></a> <a id="branches-instance_method"></a>
- **`@return`** [Array<Branch>] Every tag, depth-first, siblings in name order

### `empty?()` <a id="method-i-empty-3F"></a> <a id="empty?-instance_method"></a>
- **`@return`** [Boolean] true when there are no tags

### `initialize(root)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `root` [Hash] Nested Hash of tag name segments
- **`@return`** [TagTree] a new instance of TagTree

### `max_depth()` <a id="method-i-max_depth"></a> <a id="max_depth-instance_method"></a>
- **`@return`** [Integer] Number of levels in the deepest tag (0 when empty)

### `to_h()` <a id="method-i-to_h"></a> <a id="to_h-instance_method"></a>
- **`@return`** [Hash] Nested Hash of tag name segments

### `to_mermaid(direction)` <a id="method-i-to_mermaid"></a> <a id="to_mermaid-instance_method"></a>
- **`@param`** `direction` [String] Flow direction: 'TD', 'LR', 'BT' or 'RL'
- **`@return`** [String] Mermaid flowchart

### `to_svg(title)` <a id="method-i-to_svg"></a> <a id="to_svg-instance_method"></a>
- **`@param`** `title` [String] Title drawn at the top
- **`@return`** [String] SVG markup (dark theme, transparent background)

### `to_text()` <a id="method-i-to_text"></a> <a id="to_text-instance_method"></a>
- **`@return`** [String] Directory-style text tree
