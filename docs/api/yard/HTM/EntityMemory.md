# Module HTM::EntityMemory <a id="module-HTM-EntityMemory"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/entity_memory.rb |

HTM's entity API: who and what memory is about. Lists and describes the
entities nodes mention, corrects them by hand (link, unlink, merge, alias),
and answers "what do we hold about X" and "forget X". Mixed into HTM; relies
on the host's @long_term_memory, @working_memory, #update_robot_activity and
#enrich.

An entity is named by its name, one of its aliases, its id or its
HTM::Models::Entity. A name that entities of several types share raises
HTM::EntityError: name the entity by its id (#entity takes type: to find it).
Every answer is about the canonical entity and covers everything merged into
it. Answers are plain Hashes (HTM::EntityMemory::Facts); HTM::NodeView turns
them into JSON-ready views.

## Constants
### `TIMELINE_NODES` <a id="constant-TIMELINE_NODES"></a> <a id="TIMELINE_NODES-constant"></a>
Latest nodes an entity's timeline starts from (HTM#timeline(entity:))

## Public Instance Methods
### `add_entity(node_id, name, type:)` <a id="method-i-add_entity"></a> <a id="add_entity-instance_method"></a>
Record that a node mentions an entity (created when memory does not know it).
The link reaches the node's propositions that name it.
- **`@param`** `node_id` [Integer] the node
- **`@param`** `name` [String] the entity's name or alias
- **`@param`** `type` [String, Symbol] its type (one of HTM.config.entity_types)
- **`@raise`** [ValidationError] for a node_id that is not a positive Integer
- **`@raise`** [NotFoundError] when there is no such node
- **`@raise`** [EntityError] for a blank name or a type that is not configured
- **`@return`** [Hash] the entity as { id:, name:, type: }

**`@example`**
```ruby
htm.add_entity(42, "Alice Chen", type: :person)
```

### `alias_entity(name, alias_text)` <a id="method-i-alias_entity"></a> <a id="alias_entity-instance_method"></a>
Record another name for an entity
- **`@param`** `name` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `alias_text` [String] the other name
- **`@raise`** [ValidationError] for a blank alias
- **`@raise`** [NotFoundError, EntityError] as for #entity, and when the alias is
another entity's name (merge the two instead)
- **`@return`** [Hash] the entity's summary (see #entity)

**`@example`**
```ruby
htm.alias_entity("Alice Chen", "Dr. Chen")
```

### `delete_entity(name_or_id, type: nil)` <a id="method-i-delete_entity"></a> <a id="delete_entity-instance_method"></a>
Delete an entity nothing mentions: a leftover of a correction, or a mistake. A
soft delete: its row, aliases and the mentions soft-deleted nodes have of it
stay stored, and no lookup finds it any more.
- **`@param`** `name_or_id` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `type` [String, Symbol, nil] entity type, for a name several types share
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@raise`** [EntityError] when active nodes still mention it (#forget_entity or
#remove_entity first), other entities are merged into it (#unmerge_entity first),
or it has a profile (#profile_remove its entries first)
- **`@return`** [Hash] the entity's summary (see #entity) as it was

**`@example`**
```ruby
htm.delete_entity("Mercury", type: :person)
```

### `entities(type: nil, limit: 20, unmentioned: false)` <a id="method-i-entities"></a> <a id="entities-instance_method"></a>
The entities memory mentions most
- **`@param`** `type` [String, Symbol, Array, nil] only entities of these types
- **`@param`** `limit` [Integer] entities at most
- **`@param`** `unmentioned` [Boolean] list instead the entities no active node mentions
(under any name merged into them), by name: the ones #delete_entity can remove
- **`@raise`** [ValidationError] for a limit that is not a positive Integer
- **`@return`** [Array<Hash>] entity summaries (see #entity), most mentioned first;
entities no active node mentions are left out

**`@example`**
```ruby
htm.entities(type: :person, limit: 5).map { [it[:name], it[:mention_count]] }
htm.entities(unmentioned: true).map { it[:name] }
```

### `entity(name_or_id, type: nil)` <a id="method-i-entity"></a> <a id="entity-instance_method"></a>
One entity: its names, how often and when memory mentions it
- **`@param`** `name_or_id` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `type` [String, Symbol, nil] entity type, for a name several types share
- **`@raise`** [NotFoundError] when memory knows no such entity
- **`@raise`** [EntityError] when the name stands for several entities
- **`@return`** [Hash] { id:, name:, type:, description:, aliases:, mention_count:, first_seen_at:, last_seen_at: }
where aliases are its other names (its aliases, and the names and aliases merged
into it) and the two dates are Times (nil when no active node mentions it)

**`@example`**
```ruby
htm.entity("Dr. Chen") # => { id: 7, name: "Alice Chen", type: "person", aliases: ["Dr. Chen"], ... }
```

### `entity_nodes(name, as_of: nil, timeframe: nil, limit: 20)` <a id="method-i-entity_nodes"></a> <a id="entity_nodes-instance_method"></a>
The active nodes that mention an entity, latest event first
- **`@param`** `name` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `as_of` [Time, Date, String, nil] only nodes whose state was true at that moment
- **`@param`** `timeframe` [nil, Range, Array<Range>, Date, Time, String] only nodes that happened then
- **`@param`** `limit` [Integer] nodes at most
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@raise`** [ValidationError] for an invalid limit, as_of or timeframe
- **`@return`** [Array<HTM::Models::Node>]

**`@example`**
```ruby
htm.entity_nodes("Alice Chen", as_of: "2025-01-01").map(&:content)
```

### `entity_report(name)` <a id="method-i-entity_report"></a> <a id="entity_report-instance_method"></a>
What memory holds about an entity
- **`@param`** `name` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@return`** [Hash] { entity:, counts:, related:, nodes: } (see Facts.report)

**`@example`**
```ruby
report = htm.entity_report("Alice Chen")
report[:counts] # => { nodes: 12, deleted_nodes: 1, mentions: 15 }
```

### `forget_entity(name, confirm: nil)` <a id="method-i-forget_entity"></a> <a id="forget_entity-instance_method"></a>
Forget an entity: soft-delete every active node that mentions it, and every
entry of its profile. HTM#restore brings a node back, and its mentions with
it; #profile_restore brings a profile entry back. The entity's own row (name
and aliases) stays, with nothing active mentioning it.
- **`@param`** `name` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `confirm` [Symbol] must be :confirmed
- **`@raise`** [ArgumentError] without confirm: :confirmed
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@return`** [Array<Integer>] ids of the nodes soft-deleted

**`@example`**
```ruby
ids = htm.forget_entity("Alice Chen", confirm: :confirmed)
ids.each { htm.restore(it) }   # undo
```

### `merge_entities(name, into:)` <a id="method-i-merge_entities"></a> <a id="merge_entities-instance_method"></a>
Merge one entity into another: its name, aliases, mentions and profile entries
count for the target from now on. Nothing is rewritten, so #unmerge_entity
undoes it. The target's profile lists its own entries first; when the two
profiles together hold more than profile.max_entries, the entries past the
limit are kept, marked :over_limit and left out of contexts until some are
removed (#profile).
- **`@param`** `name` [String, Integer, HTM::Models::Entity] the duplicate
- **`@param`** `into` [String, Integer, HTM::Models::Entity] the entity that stays
- **`@raise`** [NotFoundError, EntityError] as for #entity, and when both are the same entity
- **`@return`** [Hash] the target's summary (see #entity)

**`@example`**
```ruby
htm.merge_entities("A. Chen", into: "Alice Chen")
```

### `related_entities(name, limit: 10)` <a id="method-i-related_entities"></a> <a id="related_entities-instance_method"></a>
The entities mentioned together with an entity
- **`@param`** `name` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `limit` [Integer] entities at most
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@raise`** [ValidationError] for a limit that is not a positive Integer
- **`@return`** [Array<Hash>] { id:, name:, type:, weight: } with weight the number of
active nodes mentioning both, heaviest first

**`@example`**
```ruby
htm.related_entities("Alice Chen") # => [{ id: 9, name: "Globex", type: "organization", weight: 4 }]
```

### `remove_entity(node_id, name, type: nil)` <a id="method-i-remove_entity"></a> <a id="remove_entity-instance_method"></a>
Remove an entity from a node: every mention of it there, under any name. The
propositions extracted from the node lose the mentions they inherited from it,
unless another of their sources still mentions the entity.
- **`@param`** `node_id` [Integer] the node
- **`@param`** `name` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `type` [String, Symbol, nil] entity type, for a name several types share
- **`@raise`** [ValidationError] for a node_id that is not a positive Integer
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@return`** [Integer] mentions removed (0 when the node did not mention it)

**`@example`**
```ruby
htm.remove_entity(42, "Alice Chen")
```

### `unmerge_entity(name)` <a id="method-i-unmerge_entity"></a> <a id="unmerge_entity-instance_method"></a>
Undo a merge: the entity stands for itself again, with the aliases, mentions
and profile entries it had
- **`@param`** `name` [String, Integer, HTM::Models::Entity] the merged entity's own name, id or record
- **`@raise`** [NotFoundError] when no merged entity has that name or id
- **`@raise`** [EntityError] when several do, or another entity took its name meanwhile
- **`@return`** [Hash] its summary (see #entity)

**`@example`**
```ruby
htm.unmerge_entity("A. Chen")
```
