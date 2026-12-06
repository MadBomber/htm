# Class HTM::Robots::Actions::EntityPair <a id="class-HTM-Robots-Actions-EntityPair"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/robots/entity_actions.rb |

Two entities a team reviewed together. The review is a timestamp in the
metadata of the entity with the lower id, under robot_review.<team>.<the other
id>, written without touching updated_at. A stamped pair stays reviewed until
the stamp is removed.

## Attributes
### `high` [R] <a id="attribute-i-high"></a> <a id="high-instance_method"></a>
Returns the value of attribute high
- **`@return`** [Object] the current value of high

### `low` [R] <a id="attribute-i-low"></a> <a id="low-instance_method"></a>
Returns the value of attribute low
- **`@return`** [Object] the current value of low

## Public Class Methods
### `of(entity_ids)` <a id="method-c-of"></a> <a id="of-class_method"></a>
- **`@param`** `entity_ids` [Array<Integer>] the two entities, in any order
- **`@raise`** [ArgumentError] unless there are two different ids
- **`@return`** [EntityPair]

## Public Instance Methods
### `ids()` <a id="method-i-ids"></a> <a id="ids-instance_method"></a>
- **`@return`** [Array<Integer>] the two ids, lower first

### `reviewed?(team = ENTITY_TEAM)` <a id="method-i-reviewed-3F"></a> <a id="reviewed?-instance_method"></a>
Whether `team` has reviewed the pair
- **`@param`** `team` [String]
- **`@return`** [Boolean]

### `stamp(team = ENTITY_TEAM)` <a id="method-i-stamp"></a> <a id="stamp-instance_method"></a>
Stamps the pair as reviewed by `team`
- **`@param`** `team` [String]
- **`@return`** [EntityPair] self
