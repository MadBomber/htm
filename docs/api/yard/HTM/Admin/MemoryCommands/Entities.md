# Class HTM::Admin::MemoryCommands::Entities <a id="class-HTM-Admin-MemoryCommands-Entities"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::Admin::MemoryCommands::Base](Base.md) |
| **Defined in** | lib/htm/admin/memory_commands/entities.rb |

The entity commands (htm entities ...): list and describe the entities memory
mentions, find the memories about one, and correct entities by hand (link,
unlink, merge, unmerge, alias).

An entity is named by its name, one of its aliases or its id; the console's
type (--type) picks one when entities of several types share the name.

**`@example`**
```ruby
HTM::Admin::MemoryCommands::Entities.new(json: true).show("Alice Chen")
HTM::Admin::MemoryCommands::Entities.new(type: "product").show("Mercury")
```

## Public Instance Methods
### `about(name)` <a id="method-i-about"></a> <a id="about-instance_method"></a>
What memory holds about an entity: its names, counts, the entities named with
it and every active memory mentioning it, oldest first
- **`@return`** [Hash] NodeView.entity_report_view

### `add(node_id, name)` <a id="method-i-add"></a> <a id="add-instance_method"></a>
Record that a node mentions an entity of the console's type (created when
memory does not know it)
- **`@raise`** [HTM::Admin::Error] for a type that is not configured
- **`@return`** [Hash] { node_id:, entity: { id:, name:, type: } }

### `alias_entity(name, alias_text)` <a id="method-i-alias_entity"></a> <a id="alias_entity-instance_method"></a>
Record another name for an entity
- **`@return`** [Hash] its entity view

### `delete(name)` <a id="method-i-delete"></a> <a id="delete-instance_method"></a>
Delete an entity that no memory mentions (HTM#delete_entity)
- **`@raise`** [HTM::EntityError] when memories still mention it or entities are merged into it
- **`@return`** [Hash] { entity: { id:, name:, type: }, deleted: true }

### `initialize(type: nil)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `type` [String, nil] the entity type of the command (--type): the type of the
entities it names, lists (list) or creates (add)
- **`@return`** [Entities] a new instance of Entities

### `list(limit: 20, **which)` <a id="method-i-list"></a> <a id="list-instance_method"></a>
The entities memory mentions most (those of the console's type, when it has
one)
- **`@param`** `limit` [Integer] entities at most
- **`@param`** `which` [Hash] unmentioned: true lists the entities no memory mentions instead, by name
- **`@raise`** [HTM::Admin::Error] for a type no entity has
- **`@return`** [Hash] { type:, unmentioned:, count:, entities: }

### `merge(from, into)` <a id="method-i-merge"></a> <a id="merge-instance_method"></a>
Merge one entity into another; unmerge undoes it
- **`@param`** `from` [String] the duplicate
- **`@param`** `into` [String] the entity that stays
- **`@return`** [Hash] { merged: { id:, name:, type: }, into: { id:, name:, type: } }

### `nodes(name, as_of: nil, timeframe: nil, limit: 20)` <a id="method-i-nodes"></a> <a id="nodes-instance_method"></a>
The memories that mention an entity, latest event first
- **`@param`** `filters` [Hash] as_of: (a moment the memories were true at), timeframe:, limit:
- **`@return`** [Hash] { entity:, as_of:, timeframe:, count:, nodes: }

### `related(name, limit: 10)` <a id="method-i-related"></a> <a id="related-instance_method"></a>
The entities mentioned together with an entity, most shared memories first
- **`@return`** [Hash] { entity:, count:, related: }

### `remove(node_id, name)` <a id="method-i-remove"></a> <a id="remove-instance_method"></a>
Remove an entity from a node: every mention of it there
- **`@return`** [Hash] { node_id:, entity:, removed: } with the number of mentions removed

### `show(name)` <a id="method-i-show"></a> <a id="show-instance_method"></a>
One entity: its names, when memory mentions it and the entities named with it
- **`@raise`** [HTM::NotFoundError, HTM::Admin::Error] for an unknown or shared name
- **`@return`** [Hash] the entity view (NodeView.entity_view) with related: [{ id:, name:, type:, weight: }]

### `unmerge(name)` <a id="method-i-unmerge"></a> <a id="unmerge-instance_method"></a>
Undo a merge: the entity stands for itself again
- **`@param`** `name` [String] the merged entity's own name or id
- **`@return`** [Hash] its entity view
