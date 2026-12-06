# Module HTM::Models::Entity::Merging <a id="module-HTM-Models-Entity-Merging"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/models/entity.rb |

Following and changing merged_into_id

## Constants
### `MAX_CHAIN` <a id="constant-MAX_CHAIN"></a> <a id="MAX_CHAIN-constant"></a>
Longest merged_into_id chain #canonical follows

## Public Instance Methods
### `canonical()` <a id="method-i-canonical"></a> <a id="canonical-instance_method"></a>
The entity that stands for this one: the end of its merged_into_id chain
(itself when it is not merged)
- **`@return`** [Entity]

### `family_ids()` <a id="method-i-family_ids"></a> <a id="family_ids-instance_method"></a>
Ids of this entity and of everything merged into it, transitively
- **`@return`** [Array<Integer>]

### `merge_into!(other)` <a id="method-i-merge_into-21"></a> <a id="merge_into!-instance_method"></a>
Merge this entity into `other` (into other's canonical entity when other is
itself merged). Nothing is rewritten: this entity keeps its aliases and
mentions, and its name from now on resolves to the target, as an alias would.
#unmerge! undoes it.

Runs in a transaction that locks this entity, `other` and the target, and
reads the target afresh under the lock, so two merges at once cannot make two
entities stand for each other.
- **`@param`** `other` [Entity]
- **`@raise`** [HTM::EntityError] when other is this entity or already belongs
to its family, when the two are of different types, or when
other was merged elsewhere meanwhile
- **`@return`** [Entity] the entity now standing for this one

### `merged?()` <a id="method-i-merged-3F"></a> <a id="merged?-instance_method"></a>
- **`@return`** [Boolean] whether this entity was merged into another

### `refuse_merge!(target, aimed)` <a id="method-i-refuse_merge-21"></a> <a id="refuse_merge!-instance_method"></a>
- **`@param`** `target` [Entity] the entity a merge would end at
- **`@param`** `aimed` [Integer] the id that entity had before the rows were locked
- **`@raise`** [HTM::EntityError] when this entity may not be merged into +target+

### `unmerge!()` <a id="method-i-unmerge-21"></a> <a id="unmerge!-instance_method"></a>
Undo #merge_into!: the entity stands for itself again, with the aliases and
mentions it always kept
- **`@raise`** [HTM::EntityError] when another entity took its name and type meanwhile
- **`@return`** [Entity] self
