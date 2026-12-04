# Class HTM::Robots::Actions::TagMove <a id="class-HTM-Robots-Actions-TagMove"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/robots/actions.rb |

A move of tag `from`, and the subtree under it, to the name `into`

## Attributes
### `from` [R] <a id="attribute-i-from"></a> <a id="from-instance_method"></a>
Returns the value of attribute from
- **`@return`** [Object] the current value of from

### `into` [R] <a id="attribute-i-into"></a> <a id="into-instance_method"></a>
Returns the value of attribute into
- **`@return`** [Object] the current value of into

## Public Instance Methods
### `rename(name)` <a id="method-i-rename"></a> <a id="rename-instance_method"></a>
The tag name `name` gets when the `from` subtree moves under `into`
- **`@return`** [String]

### `subtree_tags()` <a id="method-i-subtree_tags"></a> <a id="subtree_tags-instance_method"></a>
Tag `from` and its descendants

### `target_for(old_name)` <a id="method-i-target_for"></a> <a id="target_for-instance_method"></a>
The tag chain (with ancestors) `old_name` moves to

### `validate!()` <a id="method-i-validate-21"></a> <a id="validate!-instance_method"></a>
- **`@raise`** [ArgumentError] when the move is meaningless or circular
