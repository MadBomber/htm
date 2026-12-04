# Class HTM::TagTree::SvgRenderer <a id="class-HTM-TagTree-SvgRenderer"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/tag_tree.rb |

Lays a TagTree out left to right, one row per tag, and draws every non-root
tag as a rounded box with a curved edge from its parent.

## Constants
### `COLORS` <a id="constant-COLORS"></a> <a id="COLORS-constant"></a>
Not documented.

### `LAYOUT` <a id="constant-LAYOUT"></a> <a id="LAYOUT-constant"></a>
Not documented.

## Public Instance Methods
### `initialize(tree, title)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `tree` [TagTree]
- **`@param`** `title` [String]
- **`@return`** [SvgRenderer] a new instance of SvgRenderer

### `render()` <a id="method-i-render"></a> <a id="render-instance_method"></a>
- **`@return`** [String] SVG markup
