# Class HTM::EntityScope <a id="class-HTM-EntityScope"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/entity_scope.rb |

Which entities a search's nodes must mention: the entity part of
HTM::SearchFilters.

groups holds one list of entity ids per requirement, and a node passes when it
mentions an entity from every list. Each list is a whole entity family (the
entity and everything merged into it), because a merge never rewrites a
mention. An empty list is an entity nobody knows: nothing passes. types asks
for a mention of any entity of those types.

**`@example`**
```ruby
scope = HTM::EntityScope.build(entities: ['Globex', 'Acme Corp'], entity_match: :all)
scope.conditions('n.id') # => ["EXISTS (...)", "EXISTS (...)"]
```

## Constants
### `MATCHES` <a id="constant-MATCHES"></a> <a id="MATCHES-constant"></a>
How several entities combine: a node mentions any of them, or all

### `MENTION_SQL` <a id="constant-MENTION_SQL"></a> <a id="MENTION_SQL-constant"></a>
A node mentions one of the entities %<ids>s lists

### `NONE` <a id="constant-NONE"></a> <a id="NONE-constant"></a>
The scope that keeps every node

### `TYPE_FORMAT` <a id="constant-TYPE_FORMAT"></a> <a id="TYPE_FORMAT-constant"></a>
A type as it may appear in SQL: letters, digits and underscores

### `TYPE_IDS_SQL` <a id="constant-TYPE_IDS_SQL"></a> <a id="TYPE_IDS_SQL-constant"></a>
Ids of the entities of the types %<types>s lists, with everything merged into
them

## Attributes
### `groups` [R] <a id="attribute-i-groups"></a> <a id="groups-instance_method"></a>
Returns the value of attribute groups
- **`@return`** [Object] the current value of groups

### `types` [R] <a id="attribute-i-types"></a> <a id="types-instance_method"></a>
Returns the value of attribute types
- **`@return`** [Object] the current value of types

## Public Class Methods
### `build(entity: nil, entities: nil, entity_match: :any, entity_type: nil)` <a id="method-c-build"></a> <a id="build-class_method"></a>
- **`@param`** `entity` [HTM::Models::Entity, Integer, String, nil] one entity: a name, an alias, an id or the record
- **`@param`** `entities` [Array, nil] several of them
- **`@param`** `entity_match` [Symbol, String] :any (default) or :all of the entities
- **`@param`** `entity_type` [String, Symbol, Array, nil] type(s) a mentioned entity must have;
names are looked up among these types only
- **`@raise`** [HTM::ValidationError] for an unknown match mode or a malformed type
- **`@return`** [EntityScope]

### `family(ref, types)` <a id="method-c-family"></a> <a id="family-class_method"></a>
Ids of the family of every entity `ref` stands for; empty when unknown
- **`@param`** `ref` [HTM::Models::Entity, Integer, String] see HTM::EntityLookup.candidates
- **`@param`** `types` [Array<String>] types a name is looked up in (empty for all)
- **`@return`** [Array<Integer>]

### `match!(value)` <a id="method-c-match-21"></a> <a id="match!-class_method"></a>
- **`@param`** `value` [Symbol, String, nil] :any or :all (nil is :any)
- **`@raise`** [HTM::ValidationError] for anything else
- **`@return`** [Symbol]

### `types!(value)` <a id="method-c-types-21"></a> <a id="types!-class_method"></a>
- **`@param`** `value` [String, Symbol, Array, nil] entity type(s); a String may list several, comma-separated
- **`@raise`** [HTM::ValidationError] for a type that is not letters, digits and underscores
- **`@return`** [Array<String>] normalized, distinct; empty for no type filter

### `united(families)` <a id="method-c-united"></a> <a id="united-class_method"></a>
- **`@param`** `families` [Array<Array<Integer>>] one family per entity asked for
- **`@return`** [Array<Array<Integer>>] one requirement, any of them: their union; none for no families

## Public Instance Methods
### `cache_key()` <a id="method-i-cache_key"></a> <a id="cache_key-instance_method"></a>
- **`@return`** [Array] values identifying the scope in a cache key

### `conditions(node_id)` <a id="method-i-conditions"></a> <a id="conditions-instance_method"></a>
SQL conditions to AND into a WHERE clause
- **`@param`** `node_id` [String] the node id column, qualified ("nodes.id", "n.id"): a bare "id" would
read node_entities.id inside the subquery
- **`@return`** [Array<String>]

### `none?()` <a id="method-i-none-3F"></a> <a id="none?-instance_method"></a>
- **`@return`** [Boolean] true when the scope filters nothing
