# Module HTM::Models::Entity::Scopes <a id="module-HTM-Models-Entity-Scopes"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/models/entity.rb |

Dataset methods (scopes), also available as Entity class methods

## Constants
### `MENTIONED_SQL` <a id="constant-MENTIONED_SQL"></a> <a id="MENTIONED_SQL-constant"></a>
Ids of the canonical entities whose family an active node mentions

## Public Instance Methods
### `active()` <a id="method-i-active"></a> <a id="active-instance_method"></a>
Not documented.

### `canonical()` <a id="method-i-canonical"></a> <a id="canonical-instance_method"></a>
Entities that stand for themselves (not merged into another)

### `deleted()` <a id="method-i-deleted"></a> <a id="deleted-instance_method"></a>
Not documented.

### `mentioned()` <a id="method-i-mentioned"></a> <a id="mentioned-instance_method"></a>
Canonical entities that an active node mentions, under their own name or that
of anything merged into them

### `merged()` <a id="method-i-merged"></a> <a id="merged-instance_method"></a>
Entities merged into another

### `named(name)` <a id="method-i-named"></a> <a id="named-instance_method"></a>
Entities named `name`, whatever the case. PostgreSQL lower-cases both sides,
as the unique index does: Ruby's downcase differs from it for some letters
("İ", "ǅ").

### `of_type(*types)` <a id="method-i-of_type"></a> <a id="of_type-instance_method"></a>
Entities of the given type(s)

### `search(text, min_similarity: 0.3)` <a id="method-i-search"></a> <a id="search-instance_method"></a>
Entities whose name or an alias resembles `text` (pg_trgm), most similar name
first. Merged entities are included; call #canonical on a result for the
entity that stands for it.
- **`@param`** `text` [String]
- **`@param`** `min_similarity` [Float] 0.0-1.0 trigram similarity to reach
- **`@return`** [Sequel::Dataset]

### `unmentioned()` <a id="method-i-unmentioned"></a> <a id="unmentioned-instance_method"></a>
Canonical entities that no active node mentions, under their own name or that
of anything merged into them

### `with_alias(name)` <a id="method-i-with_alias"></a> <a id="with_alias-instance_method"></a>
Entities with `name` as an alias, whatever the case

### `with_deleted()` <a id="method-i-with_deleted"></a> <a id="with_deleted-instance_method"></a>
Not documented.

### `with_ids(ids)` <a id="method-i-with_ids"></a> <a id="with_ids-instance_method"></a>
Entities with any of the given ids
