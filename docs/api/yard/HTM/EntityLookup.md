# Class HTM::EntityLookup <a id="class-HTM-EntityLookup"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/entity_lookup.rb |

Entity Lookup - from what a caller has (a name, an alias, an id, an Entity, a
search query) to the entities memory knows. Never creates an entity and never
asks an LLM.

**`@example`**
```ruby
HTM::EntityLookup.find!('Dr. Chen')                    # => the entity "Alice Chen"
HTM::EntityLookup.candidates('Mercury')                # => [planet, element] when the name is shared
HTM::EntityLookup.named_in('what did Alice Chen say')  # => [the entity "Alice Chen"]
```

## Constants
### `BY_NODE_SQL` <a id="constant-BY_NODE_SQL"></a> <a id="BY_NODE_SQL-constant"></a>
Each node's entities, resolved through merges to the entity standing for them;
soft-deleted entities are left out

### `LABELS_SQL` <a id="constant-LABELS_SQL"></a> <a id="LABELS_SQL-constant"></a>
Names and aliases equal, case ignored, to one of the phrases bound to it, each
with its entity's id. PostgreSQL lower-cases both sides, as the indexes do.

## Public Class Methods
### `by_node(node_ids)` <a id="method-c-by_node"></a> <a id="by_node-class_method"></a>
The entities (canonical, as { id:, name:, type: }) each node mentions, in one
query
- **`@param`** `node_ids` [Array<Integer>]
- **`@return`** [Hash{Integer => Array<Hash>}] node id => its entities by name; nodes without any are left out

### `candidates()` <a id="method-c-candidates"></a> <a id="candidates-class_method"></a>
The entities a reference stands for (see #candidates)
- **`@param`** `ref` [HTM::Models::Entity, Integer, String] an entity, an id or a name or alias
- **`@param`** `type` [String, Symbol, Array, nil] entity type(s) a name is looked up in
- **`@return`** [Array<HTM::Models::Entity>]

### `find()` <a id="method-c-find"></a> <a id="find-class_method"></a>
The one entity a reference stands for (see #entity)
- **`@return`** [HTM::Models::Entity, nil] nil when unknown or shared by several entities

### `find!()` <a id="method-c-find-21"></a> <a id="find!-class_method"></a>
The one entity a reference stands for, or an error saying why not (see
#entity!)
- **`@raise`** [HTM::NotFoundError] when no entity has that name, alias or id
- **`@raise`** [HTM::EntityError] when several entities share the name
- **`@return`** [HTM::Models::Entity]

### `labels(phrases)` <a id="method-c-labels"></a> <a id="labels-class_method"></a>
The names and aliases equal to one of the phrases, case ignored
- **`@param`** `phrases` [Array<String>]
- **`@return`** [Array<Array(Integer, String)>] entity id and the name or alias, one pair per match

### `named_in(text)` <a id="method-c-named_in"></a> <a id="named_in-class_method"></a>
The known entities a text names, by a whole-word match of their names and
aliases, whatever the case; a short one-word name only as written (see
Phrases.as_written?). One query when the text names nothing, two when it does;
none for a blank text.
- **`@param`** `text` [String, nil] e.g. a search query
- **`@return`** [Array<HTM::Models::Entity>] canonical, distinct

## Public Instance Methods
### `candidates()` <a id="method-i-candidates"></a> <a id="candidates-instance_method"></a>
The entities the reference stands for: usually one, several when a name is
shared (the same name under two types), none when unknown
- **`@return`** [Array<HTM::Models::Entity>] canonical, distinct, not soft-deleted

### `entity()` <a id="method-i-entity"></a> <a id="entity-instance_method"></a>
- **`@return`** [HTM::Models::Entity, nil] the one entity the reference stands
for; nil when unknown or shared by several entities

### `entity!()` <a id="method-i-entity-21"></a> <a id="entity!-instance_method"></a>
- **`@raise`** [HTM::NotFoundError] when no entity has that name, alias or id
- **`@raise`** [HTM::EntityError] when several entities share the name
- **`@return`** [HTM::Models::Entity] the one entity the reference stands for

### `initialize(ref, type: nil)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `ref` [HTM::Models::Entity, Integer, String] an entity, an id (also
as digits in a String, when no entity has that name) or a name or alias
- **`@param`** `type` [String, Symbol, Array, nil] entity type(s) a name is looked up in
- **`@return`** [EntityLookup] a new instance of EntityLookup
