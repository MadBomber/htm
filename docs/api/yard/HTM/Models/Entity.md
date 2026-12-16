# Class HTM::Models::Entity <a id="class-HTM-Models-Entity"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | [HTM::Models::Entity::Families](Entity/Families.md) |
| **Includes** | [HTM::Models::Entity::Mentions](Entity/Mentions.md), [HTM::Models::Entity::Merging](Entity/Merging.md), [HTM::Models::Entity::SoftDeletion](Entity/SoftDeletion.md) |
| **Defined in** | lib/htm/models/entity.rb |

Entity: one real-world thing memory knows by name (a person, an organization,
a place, ...), linked to the nodes that mention it through node_entities.

Merging is reversible: a merged entity keeps its row, its aliases and its
mentions and only gains merged_into_id. The entity that stands for it is
#canonical (the end of the merged_into_id chain), and the entity with
everything merged into it is its family (#family_ids). Every lookup of nodes,
counts and dates covers the family and reads active nodes only, so a
soft-deleted node drops out and returns on restore.

**`@example`**
```ruby
alice = HTM::Models::Entity.lookup('Alice Chen', type: :person)
alice.nodes.all          # active nodes mentioning her under any name
alice.mention_count      # how many
HTM::Models::Entity.lookup('A. Chen').merge_into!(alice)
```

## Constants
### `FAMILY_SQL` <a id="constant-FAMILY_SQL"></a> <a id="FAMILY_SQL-constant"></a>
Every entity in the families of the ids bound to it (the ids themselves and
everything merged into them, transitively)

### `ID` <a id="constant-ID"></a> <a id="ID-constant"></a>
entities.id, qualified so it stays unambiguous in joins

### `MENTIONS_SQL` <a id="constant-MENTIONS_SQL"></a> <a id="MENTIONS_SQL-constant"></a>
What a mention count is, wherever one is computed in SQL: for each root_id,
the distinct active nodes mentioning any of its ids. %<members>s is a FROM
item named r with the columns id (an entity) and root_id (the entity it counts
for); %<columns>s adds columns (each with its leading comma) after
mention_count.

### `NAME` <a id="constant-NAME"></a> <a id="NAME-constant"></a>
entities.name, likewise qualified

### `SIMILAR_SQL` <a id="constant-SIMILAR_SQL"></a> <a id="SIMILAR_SQL-constant"></a>
Entities of one type whose name or alias is similar to a name

### `STATS_SQL` <a id="constant-STATS_SQL"></a> <a id="STATS_SQL-constant"></a>
Each canonical entity with how often and when active nodes mention its family;
%<filter>s narrows the canonical entities

## Public Class Methods
### `family_ids_for(ids)` <a id="method-c-family_ids_for"></a> <a id="family_ids_for-class_method"></a>
Ids of the given entities and of everything merged into them, transitively
- **`@param`** `ids` [Array<Integer>]
- **`@return`** [Array<Integer>] sorted; empty for no ids

### `family_names(ids)` <a id="method-c-family_names"></a> <a id="family_names-class_method"></a>
Every name the given entities answer to: their names and aliases, and those of
everything merged into them
- **`@param`** `ids` [Integer, Array<Integer>]
- **`@return`** [Array<String>] distinct

### `ids_of(entities)` <a id="method-c-ids_of"></a> <a id="ids_of-class_method"></a>
Entity ids for anything that names entities
- **`@param`** `entities` [Entity, Integer, Array<Entity, Integer>]
- **`@return`** [Array<Integer>]

### `lock_for_merge(ids)` <a id="method-c-lock_for_merge"></a> <a id="lock_for_merge-class_method"></a>
Lock entity rows for a merge (FOR UPDATE, in id order, so two merges never
wait on each other in a circle)
- **`@param`** `ids` [Array<Integer>]
- **`@return`** [Array<Integer>] the ids locked

### `lookup(name, type: nil)` <a id="method-c-lookup"></a> <a id="lookup-class_method"></a>
The entity a name stands for. Tried in order, stopping at the first that
matches anything: an unmerged entity with that name, a merged entity with that
name (resolved to its canonical entity), an alias (likewise resolved). Case is
ignored.
- **`@param`** `name` [String]
- **`@param`** `type` [String, Symbol, nil] restrict to one entity type
- **`@return`** [Entity, nil] nil when nothing matches, or when the name
stands for more than one entity (e.g. across types, with no type given)

### `lookup_tiers(scope, name)` <a id="method-c-lookup_tiers"></a> <a id="lookup_tiers-class_method"></a>
The datasets .lookup tries, in order
- **`@param`** `scope` [Sequel::Dataset] entities to look in
- **`@param`** `name` [String]
- **`@return`** [Array<Sequel::Dataset>]

### `matched(name, type: nil)` <a id="method-c-matched"></a> <a id="matched-class_method"></a>
The entity row a name matches, by the tiers of .lookup: the entity itself,
which may be a merged one (its #canonical is what .lookup returns). A mention
written against this row goes back to its entity when a merge is undone.
- **`@param`** `name` [String]
- **`@param`** `type` [String, Symbol, nil] restrict to one entity type
- **`@return`** [Entity, nil] nil when .lookup gives nil

### `most_mentioned(type: nil, limit: 20)` <a id="method-c-most_mentioned"></a> <a id="most_mentioned-class_method"></a>
Canonical entities that active nodes mention, most mentioned first. Each
carries mention_count, first_seen_at and last_seen_at, so reading those costs
no further query.
- **`@param`** `type` [String, Symbol, Array, nil] restrict to these entity types
(a String may list several, comma-separated)
- **`@param`** `limit` [Integer]
- **`@raise`** [HTM::ValidationError] for a type that is not letters, digits and underscores
- **`@return`** [Array<Entity>]

### `names_by_type(types, limit: 20)` <a id="method-c-names_by_type"></a> <a id="names_by_type-class_method"></a>
Names of the canonical entities active nodes mention, by type, newest first:
what an extractor is shown so it reuses known names. An entity nothing active
mentions (never linked, or forgotten) is not shown.
- **`@param`** `types` [Array<String, Symbol>]
- **`@param`** `limit` [Integer] names per type
- **`@return`** [Hash{String => Array<String>}] types with no entities are left out

### `newest_names(type, limit)` <a id="method-c-newest_names"></a> <a id="newest_names-class_method"></a>
Names of the newest canonical entities of one type that active nodes mention
- **`@param`** `type` [String, Symbol]
- **`@param`** `limit` [Integer]
- **`@return`** [Array<String>]

### `owner(rows, standing)` <a id="method-c-owner"></a> <a id="owner-class_method"></a>
Which of the `rows` a name matched owns it, given the one entity they stand
for: that entity when it is among them, else the oldest row merged into it
- **`@param`** `rows` [Array<Entity>]
- **`@param`** `standing` [Entity]
- **`@return`** [Entity]

### `similar_to(name, type:, min_similarity:)` <a id="method-c-similar_to"></a> <a id="similar_to-class_method"></a>
Canonical entities of one type whose name, or an alias, resembles `name`
(pg_trgm similarity); merged matches give the entity standing for them
- **`@param`** `name` [String]
- **`@param`** `type` [String, Symbol]
- **`@param`** `min_similarity` [Float] 0.0-1.0
- **`@return`** [Array<Entity>] distinct, ordered by id

### `standing_for(entities)` <a id="method-c-standing_for"></a> <a id="standing_for-class_method"></a>
The distinct active entities standing for the given ones
- **`@param`** `entities` [Array<Entity>]
- **`@return`** [Array<Entity>]

## Public Instance Methods
### `add_alias(text)` <a id="method-i-add_alias"></a> <a id="add_alias-instance_method"></a>
Record another spelling of this entity. Its own name, a blank and an alias it
already has (whatever the case) are ignored.
- **`@param`** `text` [String]
- **`@return`** [HTM::Models::EntityAlias, nil] the alias; nil when ignored as blank or as the name

### `aliases()` <a id="method-i-aliases"></a> <a id="aliases-instance_method"></a>
This entity's aliases
- **`@return`** [Array<String>] sorted

### `before_validation()` <a id="method-i-before_validation"></a> <a id="before_validation-instance_method"></a>
Not documented.

### `canonical()` <a id="method-i-canonical"></a> <a id="canonical-instance_method"></a>
The entity that stands for this one: the end of its merged_into_id chain
(itself when it is not merged)
- **`@return`** [Entity]

### `deleted?()` <a id="method-i-deleted-3F"></a> <a id="deleted?-instance_method"></a>
- **`@return`** [Boolean] whether the entity is soft-deleted

### `family_ids()` <a id="method-i-family_ids"></a> <a id="family_ids-instance_method"></a>
Ids of this entity and of everything merged into it, transitively
- **`@return`** [Array<Integer>]

### `first_seen_at()` <a id="method-i-first_seen_at"></a> <a id="first_seen_at-instance_method"></a>
Event time (occurred_at) of the earliest active node mentioning it
- **`@return`** [Time, nil]

### `last_seen_at()` <a id="method-i-last_seen_at"></a> <a id="last_seen_at-instance_method"></a>
Event time (occurred_at) of the latest active node mentioning it
- **`@return`** [Time, nil]

### `learn_alias(text)` <a id="method-i-learn_alias"></a> <a id="learn_alias-instance_method"></a>
Record `text` as an alias (see #add_alias), unless another entity of the type
is named so: the text would resolve to that entity, not this one, and undoing
a merge could not give it back
- **`@param`** `text` [String]
- **`@return`** [HTM::Models::EntityAlias, nil]

### `mention_count()` <a id="method-i-mention_count"></a> <a id="mention_count-instance_method"></a>
How many active nodes mention this entity or anything merged into it
- **`@return`** [Integer]

### `mentions()` <a id="method-i-mentions"></a> <a id="mentions-instance_method"></a>
The node_entities rows of this entity's family on active nodes
- **`@return`** [Sequel::Dataset] of HTM::Models::NodeEntity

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

### `names()` <a id="method-i-names"></a> <a id="names-instance_method"></a>
Every name this entity goes by: its name, then its aliases
- **`@return`** [Array<String>]

### `nodes()` <a id="method-i-nodes"></a> <a id="nodes-instance_method"></a>
Active nodes mentioning this entity or anything merged into it
- **`@return`** [Sequel::Dataset] of HTM::Models::Node

### `refuse_merge!(target, aimed)` <a id="method-i-refuse_merge-21"></a> <a id="refuse_merge!-instance_method"></a>
- **`@param`** `target` [Entity] the entity a merge would end at
- **`@param`** `aimed` [Integer] the id that entity had before the rows were locked
- **`@raise`** [HTM::EntityError] when this entity may not be merged into +target+

### `restore!()` <a id="method-i-restore-21"></a> <a id="restore!-instance_method"></a>
Restore a soft-deleted entity
- **`@return`** [Boolean] true

### `soft_delete!()` <a id="method-i-soft_delete-21"></a> <a id="soft_delete!-instance_method"></a>
Soft delete: the entity leaves every lookup, its mentions stay stored
- **`@return`** [Boolean] true

### `unmerge!()` <a id="method-i-unmerge-21"></a> <a id="unmerge!-instance_method"></a>
Undo #merge_into!: the entity stands for itself again, with the aliases and
mentions it always kept
- **`@raise`** [HTM::EntityError] when another entity took its name and type meanwhile
- **`@return`** [Entity] self

### `validate()` <a id="method-i-validate"></a> <a id="validate-instance_method"></a>
Not documented.
