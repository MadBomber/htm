# Module HTM::EntityAgreement <a id="module-HTM-EntityAgreement"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/entity_agreement.rb |

What the entities two memories mention say about the pair, for the write-time
merge of near duplicates (HTM::NearDuplicate), the consolidator and the
contradiction detector.

Entities are compared as the canonical entities standing for them, so a merged
entity and the one it was merged into count as the same. Nothing here applies
unless both memories mention entities: a memory without mentions is judged as
it was before entities existed.

The judgments are made by Pair, on plain lists of entities (anything with #id
and #entity_type) and without a database; .entities_by_node fetches the lists.

**`@example`**
```ruby
found = HTM::EntityAgreement.entities_by_node([12, 15])
HTM::EntityAgreement::Pair.new(first: found[12], second: found[15]).disagree?
```

## Public Class Methods
### `canonical_entities(entity_ids)` <a id="method-c-canonical_entities"></a> <a id="canonical_entities-class_method"></a>
The entity standing for each of the given ones
- **`@param`** `entity_ids` [Array<Integer>]
- **`@return`** [Hash{Integer => HTM::Models::Entity}] soft-deleted entities are left out

### `entities_by_node(node_ids)` <a id="method-c-entities_by_node"></a> <a id="entities_by_node-class_method"></a>
The canonical entities each node mentions
- **`@param`** `node_ids` [Array<Integer>]
- **`@return`** [Hash{Integer => Array<HTM::Models::Entity>}] every given id is a key

### `mentioned_ids(node_ids)` <a id="method-c-mentioned_ids"></a> <a id="mentioned_ids-class_method"></a>
The entities each node's mentions point at, as stored (merged ones included)
- **`@param`** `node_ids` [Array<Integer>]
- **`@return`** [Hash{Integer => Array<Integer>}] node id => entity ids; nodes without mentions are left out

### `nodes_disagree?(node_id, other_id)` <a id="method-c-nodes_disagree-3F"></a> <a id="nodes_disagree?-class_method"></a>
Whether two nodes disagree by their entities (see Pair#disagree?)
- **`@param`** `node_id` [Integer]
- **`@param`** `other_id` [Integer]
- **`@return`** [Boolean]

### `related_ids(node_id, other_ids, entities)` <a id="method-c-related_ids"></a> <a id="related_ids-class_method"></a>
The ids in `other_ids` whose nodes may be about the same thing as `node_id`:
all but those Pair#unrelated? to it
- **`@param`** `node_id` [Integer]
- **`@param`** `other_ids` [Array<Integer>]
- **`@param`** `entities` [Hash{Integer => Array}] from .entities_by_node; a node it lacks has no entities
- **`@return`** [Array<Integer>]

### `types_only_in(entities, others)` <a id="method-c-types_only_in"></a> <a id="types_only_in-class_method"></a>
Types of the entities in `entities` that `others` does not have
- **`@return`** [Array<String>]
