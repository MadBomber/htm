# Class HTM::TagTree::SvgRenderer::Layout <a id="class-HTM-TagTree-SvgRenderer-Layout"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/tag_tree.rb |

Box sizes and spacing, in SVG user units, and the elements drawn with them

## Attributes
### `column_pitch` [R] <a id="attribute-i-column_pitch"></a> <a id="column_pitch-instance_method"></a>
Returns the value of attribute column_pitch
- **`@return`** [Object] the current value of column_pitch

### `node_height` [R] <a id="attribute-i-node_height"></a> <a id="node_height-instance_method"></a>
Returns the value of attribute node_height
- **`@return`** [Object] the current value of node_height

### `node_width` [R] <a id="attribute-i-node_width"></a> <a id="node_width-instance_method"></a>
Returns the value of attribute node_width
- **`@return`** [Object] the current value of node_width

### `padding` [R] <a id="attribute-i-padding"></a> <a id="padding-instance_method"></a>
Returns the value of attribute padding
- **`@return`** [Object] the current value of padding

### `row_pitch` [R] <a id="attribute-i-row_pitch"></a> <a id="row_pitch-instance_method"></a>
Returns the value of attribute row_pitch
- **`@return`** [Object] the current value of row_pitch

### `title_height` [R] <a id="attribute-i-title_height"></a> <a id="title_height-instance_method"></a>
Returns the value of attribute title_height
- **`@return`** [Object] the current value of title_height

## Public Instance Methods
### `branch_elements(branch)` <a id="method-i-branch_elements"></a> <a id="branch_elements-instance_method"></a>
SVG elements for a non-root branch: edge from its parent, box, label
- **`@param`** `branch` [TagTree::Branch]
- **`@return`** [Array<String>]

### `column_left(column)` <a id="method-i-column_left"></a> <a id="column_left-instance_method"></a>
- **`@return`** [Integer] Left edge of a column of boxes

### `height(rows)` <a id="method-i-height"></a> <a id="height-instance_method"></a>
- **`@return`** [Integer] Drawing height (below the title) for this many rows

### `row_top(row)` <a id="method-i-row_top"></a> <a id="row_top-instance_method"></a>
- **`@return`** [Integer] Top edge of a row of boxes

### `width(columns)` <a id="method-i-width"></a> <a id="width-instance_method"></a>
- **`@return`** [Integer] Drawing width for this many columns
