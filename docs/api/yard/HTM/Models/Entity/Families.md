# Module HTM::Models::Entity::Families <a id="module-HTM-Models-Entity-Families"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/models/entity.rb |

Class methods about merged families: the row a name matches, a family's ids
and names, and locking rows for a merge

## Public Instance Methods
### `family_ids_for(ids)` <a id="method-i-family_ids_for"></a> <a id="family_ids_for-instance_method"></a>
Ids of the given entities and of everything merged into them, transitively
- **`@param`** `ids` [Array<Integer>]
- **`@return`** [Array<Integer>] sorted; empty for no ids

### `family_names(ids)` <a id="method-i-family_names"></a> <a id="family_names-instance_method"></a>
Every name the given entities answer to: their names and aliases, and those of
everything merged into them
- **`@param`** `ids` [Integer, Array<Integer>]
- **`@return`** [Array<String>] distinct

### `lock_for_merge(ids)` <a id="method-i-lock_for_merge"></a> <a id="lock_for_merge-instance_method"></a>
Lock entity rows for a merge (FOR UPDATE, in id order, so two merges never
wait on each other in a circle)
- **`@param`** `ids` [Array<Integer>]
- **`@return`** [Array<Integer>] the ids locked

### `matched(name, type: nil)` <a id="method-i-matched"></a> <a id="matched-instance_method"></a>
The entity row a name matches, by the tiers of .lookup: the entity itself,
which may be a merged one (its #canonical is what .lookup returns). A mention
written against this row goes back to its entity when a merge is undone.
- **`@param`** `name` [String]
- **`@param`** `type` [String, Symbol, nil] restrict to one entity type
- **`@return`** [Entity, nil] nil when .lookup gives nil

### `owner(rows, standing)` <a id="method-i-owner"></a> <a id="owner-instance_method"></a>
Which of the `rows` a name matched owns it, given the one entity they stand
for: that entity when it is among them, else the oldest row merged into it
- **`@param`** `rows` [Array<Entity>]
- **`@param`** `standing` [Entity]
- **`@return`** [Entity]
