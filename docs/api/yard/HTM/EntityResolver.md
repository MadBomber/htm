# Class HTM::EntityResolver <a id="class-HTM-EntityResolver"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/entity_resolver.rb |

Entity Resolver - decides which entity a name stands for, and records the
mentions that link nodes to entities.

A name is resolved in layers; only the fourth asks an LLM:

1.  an entity of that type with that name, or a merged entity's name or an
    alias leading to one (HTM::Models::Entity.lookup)
2.  only when entity.resolution is fuzzy or auto: the one entity of that type
    whose name or alias is similar enough (pg_trgm, #fuzzy_match)
3.  only when entity.resolution is auto and several entities are similar
    enough: the one HTM::EntityDisambiguator picks, given the text the name
    was found in
4.  otherwise a new entity

An ambiguous name (several entities it could stand for) is never merged
silently: unless the disambiguator names one of them it gets a new entity, and
duplicates are left to be merged later, reversibly
(HTM::Models::Entity#merge_into!, the entity_curator robot team).

**@example Link a node to an entity (the usual entry point)**
```ruby
HTM::EntityResolver.link(node, name: 'Alice Chen', type: :person, surface_text: 'Dr. Chen')
```

**@example Resolve a name, or look at its near-duplicates**
```ruby
HTM::EntityResolver.resolve(name: 'Alice Chen', type: :person)       # => Entity (found or created)
HTM::EntityResolver.new(name: 'Alice Chenn', type: :person).fuzzy_candidates
```

## Constants
### `FUZZY_MODES` <a id="constant-FUZZY_MODES"></a> <a id="FUZZY_MODES-constant"></a>
entity.resolution values that consult #fuzzy_candidates

## Attributes
### `context` [R] <a id="attribute-i-context"></a> <a id="context-instance_method"></a>
- **`@return`** [String, nil] the text the name was found in, shown to the disambiguator

### `name` [R] <a id="attribute-i-name"></a> <a id="name-instance_method"></a>
- **`@return`** [String] the normalized canonical name

### `surface_text` [R] <a id="attribute-i-surface_text"></a> <a id="surface_text-instance_method"></a>
- **`@return`** [String] the entity as written (the name when no surface text was given)

### `type` [R] <a id="attribute-i-type"></a> <a id="type-instance_method"></a>
- **`@return`** [String] the normalized entity type

## Public Class Methods
### `link(node, name:, type:, surface_text: nil, **details)` <a id="method-c-link"></a> <a id="link-class_method"></a>
Record that a node mentions an entity, resolving (or creating) the entity
first. Idempotent: linking the same node, entity and surface text again
returns the mention already stored.
- **`@param`** `node` [HTM::Models::Node, Integer] the node, or its id
- **`@param`** `name` [String] the entity's canonical name
- **`@param`** `type` [String, Symbol] one of the configured entity types
- **`@param`** `surface_text` [String, nil] the entity as written in the node
(default: name); recorded as an alias when it differs from the name
- **`@param`** `details` [Hash] confidence: (0.0-1.0), role:, start_offset:,
end_offset:. Offsets left out are found by locating the surface
text in the node's content.
- **`@raise`** [HTM::EntityError] for a blank name or a type that is not configured
- **`@raise`** [HTM::NotFoundError] when the node does not exist
- **`@raise`** [ArgumentError] for an unknown detail
- **`@return`** [HTM::Models::NodeEntity]

### `link_mentions(node, mentions)` <a id="method-c-link_mentions"></a> <a id="link_mentions-class_method"></a>
Link every mention HTM::EntityService.extract returned to a node
- **`@param`** `node` [HTM::Models::Node, Integer]
- **`@param`** `mentions` [Array<Hash>] { text:, type:, canonical_name:, confidence:, start_offset:, end_offset: }
- **`@return`** [Array<HTM::Models::NodeEntity>]

### `node_for(node)` <a id="method-c-node_for"></a> <a id="node_for-class_method"></a>
The node itself, or the active node with that id
- **`@param`** `node` [HTM::Models::Node, Integer]
- **`@raise`** [HTM::NotFoundError] when there is no such node
- **`@return`** [HTM::Models::Node]

### `resolve(**reference)` <a id="method-c-resolve"></a> <a id="resolve-class_method"></a>
The entity a name stands for, created when there is none (see #entity)
- **`@param`** `reference` [Hash] name:, type: and optionally surface_text: and context:, as for .new
- **`@raise`** [HTM::EntityError] for a blank name or a type that is not configured
- **`@return`** [HTM::Models::Entity] never a merged one; the row a mention
is written against is the resolver's #owner

## Public Instance Methods
### `disambiguate(candidates)` <a id="method-i-disambiguate"></a> <a id="disambiguate-instance_method"></a>
The one of several candidates the name refers to, as the configured
disambiguator (an LLM by default) reads it in #context
- **`@param`** `candidates` [Array<HTM::Models::Entity>]
- **`@return`** [HTM::Models::Entity, nil] nil when it names none of them, is unsure or fails

### `entity()` <a id="method-i-entity"></a> <a id="entity-instance_method"></a>
The entity the name stands for, created when there is none (see #owner)
- **`@return`** [HTM::Models::Entity] never a merged one

### `find()` <a id="method-i-find"></a> <a id="find-instance_method"></a>
The existing entity the name stands for, without creating one
- **`@return`** [HTM::Models::Entity, nil]

### `fuzzy_candidates(min_similarity: HTM.config.entity_fuzzy_threshold)` <a id="method-i-fuzzy_candidates"></a> <a id="fuzzy_candidates-instance_method"></a>
Canonical entities of the type whose name or alias resembles the name (pg_trgm
similarity). This is the seam for anything that settles near-duplicates: the
resolver itself uses it only through #fuzzy_match, and only when exactly one
candidate comes back.
- **`@param`** `min_similarity` [Float] 0.0-1.0 (default: entity.fuzzy_threshold)
- **`@return`** [Array<HTM::Models::Entity>] distinct, each standing for itself, ordered by id

### `fuzzy_match(mode: HTM.config.entity_resolution)` <a id="method-i-fuzzy_match"></a> <a id="fuzzy_match-instance_method"></a>
The entity similar enough to the name, when fuzzy resolution is on: the only
candidate, or with resolution auto the one of several that the disambiguator
picks
- **`@param`** `mode` [Symbol] entity.resolution: :exact never matches
- **`@return`** [HTM::Models::Entity, nil] nil when resolution is exact, when
nothing is similar enough, or when more than one entity is (ambiguous)
and no disambiguator settles it

### `initialize(name:, type:, surface_text: nil, context: nil)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `name` [String] the entity's canonical name
- **`@param`** `type` [String, Symbol] one of the configured entity types
- **`@param`** `surface_text` [String, nil] the entity as written (default: name)
- **`@param`** `context` [String, nil] the text the name was found in; #link_to
supplies the node's content when none is given
- **`@raise`** [HTM::EntityError] for an unusable name or a type that is not configured
- **`@return`** [EntityResolver] a new instance of EntityResolver

### `link_to(node, **details)` <a id="method-i-link_to"></a> <a id="link_to-instance_method"></a>
Record that `node` mentions the entity as the surface text. The node's content
is the context the name is resolved in, unless the resolver was given one.
- **`@param`** `node` [HTM::Models::Node]
- **`@param`** `details` [Hash] confidence:, role:, start_offset:, end_offset:
(nil values are ignored; offsets left out are located in the content)
- **`@return`** [HTM::Models::NodeEntity]

### `matched()` <a id="method-i-matched"></a> <a id="matched-instance_method"></a>
The existing entity row the name leads to (see #owner), without creating one:
the row the name matches, or the one the surface text matches when both stand
for the same entity (the text as written says best whose mention it is);
failing a match, the fuzzy one
- **`@return`** [HTM::Models::Entity, nil]

### `owner()` <a id="method-i-owner"></a> <a id="owner-instance_method"></a>
The entity row the mention and its aliases are written against, created when
the name stands for no entity. It is #entity, unless the name or the surface
text is a merged entity's own name or alias: then it is that merged entity, so
that undoing the merge (HTM::Models::Entity#unmerge!) gives it back everything
that is its own. Readers cover an entity's whole family, so while the merge
stands nothing differs. The surface text, and the name itself when it led to
an entity called something else, are recorded as the owner's aliases, except a
text that is another entity's name.
- **`@return`** [HTM::Models::Entity]
