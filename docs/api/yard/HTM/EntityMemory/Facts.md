# Module HTM::EntityMemory::Facts <a id="module-HTM-EntityMemory-Facts"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/entity_memory.rb |

Entities as plain data

## Constants
### `LISTS` <a id="constant-LISTS"></a> <a id="LISTS-constant"></a>
The Facts method that finds what HTM#entities lists, by its unmentioned: flag

### `OTHER_NAMES_SQL` <a id="constant-OTHER_NAMES_SQL"></a> <a id="OTHER_NAMES_SQL-constant"></a>
The names and aliases of everything merged into the entities bound to it, and
those entities' own aliases, by entity

### `RELATED_SQL` <a id="constant-RELATED_SQL"></a> <a id="RELATED_SQL-constant"></a>
The entities mentioned on the nodes that mention a family, with the number of
such nodes; every entity counts as its canonical entity

## Public Class Methods
### `brief(entity)` <a id="method-c-brief"></a> <a id="brief-class_method"></a>
- **`@param`** `entity` [HTM::Models::Entity]
- **`@return`** [Hash] { id:, name:, type: }

### `counted(count, noun)` <a id="method-c-counted"></a> <a id="counted-class_method"></a>
- **`@return`** [String] "1 active node", "2 active nodes", "2 merged entities"

### `delete(entity)` <a id="method-c-delete"></a> <a id="delete-class_method"></a>
Soft-deletes an entity that nothing mentions, nothing is merged into and that
has no profile
- **`@param`** `entity` [HTM::Models::Entity] a canonical entity
- **`@raise`** [HTM::EntityError] when active nodes mention it, entities are merged into it
or its profile has entries
- **`@return`** [Hash] its summary (see .summary) as it was

### `deleted_nodes(entity)` <a id="method-c-deleted_nodes"></a> <a id="deleted_nodes-class_method"></a>
- **`@return`** [Integer] soft-deleted nodes that mention the entity

### `distinct_names(names, except:)` <a id="method-c-distinct_names"></a> <a id="distinct_names-class_method"></a>
- **`@param`** `names` [Array<String>]
- **`@param`** `except` [String] a name to leave out
- **`@return`** [Array<String>] the names once each whatever the case, sorted

### `forget(entity)` <a id="method-c-forget"></a> <a id="forget-class_method"></a>
Soft-deletes every active node mentioning an entity and every entry of its
profile, in one transaction
- **`@param`** `entity` [HTM::Models::Entity] a canonical entity
- **`@return`** [Array<Integer>] the ids of the nodes

### `free_alias!(entity, text)` <a id="method-c-free_alias-21"></a> <a id="free_alias!-class_method"></a>
- **`@param`** `entity` [HTM::Models::Entity] the entity getting the alias
- **`@param`** `text` [String] the alias
- **`@raise`** [HTM::ValidationError] for a blank alias
- **`@raise`** [HTM::EntityError] when another entity has it as its name, so it would never resolve to this one
- **`@return`** [String] the alias, normalized

### `link(node_id, **reference)` <a id="method-c-link"></a> <a id="link-class_method"></a>
Links an entity to a node and to the node's propositions that name it
- **`@param`** `node_id` [Integer]
- **`@param`** `reference` [Hash] name:, type: (see HTM::EntityResolver)
- **`@raise`** [HTM::NotFoundError] when there is no such node
- **`@raise`** [HTM::EntityError] for a blank name or a type that is not configured
- **`@return`** [Hash] the entity as { id:, name:, type: }

### `merged!(ref)` <a id="method-c-merged-21"></a> <a id="merged!-class_method"></a>
The merged entity a name, id or record names: the entity itself, not the one
standing for it
- **`@param`** `ref` [HTM::Models::Entity, Integer, String]
- **`@raise`** [HTM::NotFoundError] when no merged entity matches
- **`@raise`** [HTM::EntityError] when several do
- **`@return`** [HTM::Models::Entity]

### `merged_matches(ref)` <a id="method-c-merged_matches"></a> <a id="merged_matches-class_method"></a>
- **`@return`** [Array<HTM::Models::Entity>] the merged entities +ref+ names

### `most_mentioned(type: nil, limit: 20)` <a id="method-c-most_mentioned"></a> <a id="most_mentioned-class_method"></a>
Canonical entities active nodes mention, most mentioned first
(HTM::Models::Entity.most_mentioned)
- **`@return`** [Array<HTM::Models::Entity>]

### `name_holder(entity, name)` <a id="method-c-name_holder"></a> <a id="name_holder-class_method"></a>
- **`@param`** `entity` [HTM::Models::Entity]
- **`@param`** `name` [String] normalized
- **`@return`** [HTM::Models::Entity, nil] an entity other than +entity+ that +name+ is the name of
(the canonical one, when it was merged)

### `node_fact(node, surface_texts)` <a id="method-c-node_fact"></a> <a id="node_fact-class_method"></a>
- **`@param`** `node` [HTM::Models::Node]
- **`@param`** `surface_texts` [Array<String>] how the node writes the entity
- **`@return`** [Hash] { id:, content:, mentioned_as:, occurred_at:, occurred_until:, valid_from:,
valid_until:, created_at:, epistemic_status:, confidence: } with Time (or nil) dates

### `node_filters(timeframe: nil, as_of: nil)` <a id="method-c-node_filters"></a> <a id="node_filters-class_method"></a>
The search filters for a list of an entity's nodes
- **`@param`** `timeframe` [Object, nil] as HTM#recall takes it, except :auto
- **`@param`** `as_of` [Time, Date, String, nil]
- **`@raise`** [HTM::ValidationError] for an invalid timeframe or as_of
- **`@return`** [HTM::SearchFilters]

### `other_names(entities)` <a id="method-c-other_names"></a> <a id="other_names-class_method"></a>
Every other name each entity answers to: its aliases, and the names and
aliases of what was merged into it
- **`@param`** `entities` [Array<HTM::Models::Entity>] canonical entities
- **`@return`** [Hash{Integer => Array<String>}] entity id => names, sorted; entities with none are left out

### `profile_use(entity)` <a id="method-c-profile_use"></a> <a id="profile_use-class_method"></a>
- **`@param`** `entity` [HTM::Models::Entity] a canonical entity
- **`@return`** [String, nil] that the entity has a profile and what to do first; nil when it has none

### `related(entity, limit:)` <a id="method-c-related"></a> <a id="related-class_method"></a>
- **`@param`** `entity` [HTM::Models::Entity] a canonical entity
- **`@param`** `limit` [Integer]
- **`@return`** [Array<Hash>] { id:, name:, type:, weight: }, heaviest first

### `report(entity)` <a id="method-c-report"></a> <a id="report-class_method"></a>
What memory holds about an entity
- **`@param`** `entity` [HTM::Models::Entity] a canonical entity
- **`@return`** [Hash] { entity: (see .summary), counts: { nodes:, deleted_nodes:, mentions: },
related: (see .related), nodes: [(see .node_fact)] } with the active nodes oldest event first;
deleted_nodes counts soft-deleted nodes still stored

### `resolver(known)` <a id="method-c-resolver"></a> <a id="resolver-class_method"></a>
One of remember's entities, checked
- **`@param`** `known` [Hash] { name:, type: } (String or Symbol keys), optionally with
surface_text: how the content writes the entity
- **`@raise`** [HTM::ValidationError] unless known is a Hash with a name and a type
- **`@raise`** [HTM::EntityError] for a blank name or a type that is not configured
- **`@return`** [HTM::EntityResolver] ready to link

### `summaries(entities)` <a id="method-c-summaries"></a> <a id="summaries-class_method"></a>
- **`@param`** `entities` [Array<HTM::Models::Entity>] canonical entities
- **`@return`** [Array<Hash>] their summaries, the aliases read in one query

### `summary(entity, aliases = other_names([entity]).fetch(entity.id, []))` <a id="method-c-summary"></a> <a id="summary-class_method"></a>
- **`@param`** `entity` [HTM::Models::Entity] a canonical entity
- **`@param`** `aliases` [Array<String>] its other names (looked up when not given)
- **`@return`** [Hash] { id:, name:, type:, description:, aliases:, mention_count:, first_seen_at:, last_seen_at: }
with Time (or nil) for the two dates

### `unmentioned(type: nil, limit: 20)` <a id="method-c-unmentioned"></a> <a id="unmentioned-class_method"></a>
Canonical entities no active node mentions, by name, carrying the zero counts
a summary reads so it costs no further query
- **`@param`** `type` [String, Symbol, Array, nil] only entities of these types
- **`@param`** `limit` [Integer]
- **`@return`** [Array<HTM::Models::Entity>]

### `use_of(entity, mentions)` <a id="method-c-use_of"></a> <a id="use_of-class_method"></a>
- **`@param`** `entity` [HTM::Models::Entity] a canonical entity
- **`@param`** `mentions` [Integer] active nodes mentioning it
- **`@return`** [String, nil] why the entity cannot be deleted and what to do first; nil when it can
