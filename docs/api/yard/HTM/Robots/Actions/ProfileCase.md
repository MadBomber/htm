# Class HTM::Robots::Actions::ProfileCase <a id="class-HTM-Robots-Actions-ProfileCase"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/robots/profile_actions.rb |

A memory a team reviewed for the profile of one entity. The review is a
timestamp in the node's metadata under robot_review.<team>.<entity id>,
written without touching updated_at, so the case comes back only when the
memory changes.

## Attributes
### `entity_id` [R] <a id="attribute-i-entity_id"></a> <a id="entity_id-instance_method"></a>
Returns the value of attribute entity_id
- **`@return`** [Object] the current value of entity_id

### `node_id` [R] <a id="attribute-i-node_id"></a> <a id="node_id-instance_method"></a>
Returns the value of attribute node_id
- **`@return`** [Object] the current value of node_id

## Public Instance Methods
### `reviewed?(team = PROFILE_TEAM)` <a id="method-i-reviewed-3F"></a> <a id="reviewed?-instance_method"></a>
Whether `team` has reviewed the case since the memory last changed
- **`@param`** `team` [String]
- **`@return`** [Boolean]

### `stamp(team = PROFILE_TEAM)` <a id="method-i-stamp"></a> <a id="stamp-instance_method"></a>
Stamps the case as reviewed by `team`
- **`@param`** `team` [String]
- **`@return`** [ProfileCase] self
