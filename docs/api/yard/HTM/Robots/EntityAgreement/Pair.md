# Class HTM::Robots::EntityAgreement::Pair <a id="class-HTM-Robots-EntityAgreement-Pair"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/robots/entity_agreement.rb |

The entities of two memories

## Attributes
### `first` [R] <a id="attribute-i-first"></a> <a id="first-instance_method"></a>
Returns the value of attribute first
- **`@return`** [Object] the current value of first

### `second` [R] <a id="attribute-i-second"></a> <a id="second-instance_method"></a>
Returns the value of attribute second
- **`@return`** [Object] the current value of second

## Public Instance Methods
### `comparable?()` <a id="method-i-comparable-3F"></a> <a id="comparable?-instance_method"></a>
Whether both memories name entities, so the pair can be judged by them
- **`@return`** [Boolean]

### `disagree?()` <a id="method-i-disagree-3F"></a> <a id="disagree?-instance_method"></a>
Whether the memories are about different things of one kind: each names an
entity the other does not, and those are of the same type (one memory about
Alice, the other about Bob). A memory that only adds entities to the other's
does not disagree with it.
- **`@return`** [Boolean]

### `share?()` <a id="method-i-share-3F"></a> <a id="share?-instance_method"></a>
Whether the memories have an entity in common
- **`@return`** [Boolean]

### `unrelated?()` <a id="method-i-unrelated-3F"></a> <a id="unrelated?-instance_method"></a>
Whether both memories name entities and none in common
- **`@return`** [Boolean]
