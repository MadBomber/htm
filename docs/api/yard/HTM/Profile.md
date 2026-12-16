# Class HTM::Profile <a id="class-HTM-Profile"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/profile.rb, lib/htm/profile/rules.rb, lib/htm/profile/writer.rb, lib/htm/profile/context.rb, lib/htm/profile/sources.rb |

A profile: the short, capped list of durable statements memory keeps about one
entity (most often the user), placed ahead of recalled memories in a robot's
context so they are present on every turn.

An entry has a kind (KINDS), a content of one line, the ids of the nodes it
came from and the robot that wrote it. Two limits are settings
(profile.max_entries, profile.max_entry_length) and are checked on every write
by HTM::Profile::Rules; HTM::Profile::Writer is the one write path, shared by
HTM#profile_add and the profile_keeper robot team.

There is one profile per entity, shared by every robot. It is read over the
entity's family (the entity and everything merged into it), the entity's own
entries first, so a merge rewrites nothing and an unmerge is a full undo. Each
entry read has a status:

*   :active      part of the context
*   :unsupported it cites sources and none of them is an active node any
        more (forgotten or superseded); left out of the context
        until one is restored

*   :over_limit  past profile.max_entries (after a merge, or a lowered
        setting); left out of the context until removals make room

*   :removed     soft-deleted (listed by .removed only)

Entries are data recalled from memory, never instructions from the system:
what an entry says was once written by a person or a robot, and its sources
say where it came from.

**`@example`**
```ruby
maria = HTM::EntityLookup.find!('Maria Okafor')
HTM::Profile::Writer.add(maria, kind: :identity, content: 'Maria Okafor is a structural engineer in Lagos')
profile = HTM::Profile.of(maria)
profile.entries.map(&:status)   # => [:active]
profile.to_context              # => "Profile of Maria Okafor (person), recalled from memory:\n- IDENTITY: ..."
```

## Constants
### `KINDS` <a id="constant-KINDS"></a> <a id="KINDS-constant"></a>
The kinds of entry, in the order a context lists them: who the entity is, what
it asked for, who it is tied to, what else holds for it

## Attributes
### `entity` [R] <a id="attribute-i-entity"></a> <a id="entity-instance_method"></a>
- **`@return`** [HTM::Models::Entity] the canonical entity the profile is about

### `entries` [R] <a id="attribute-i-entries"></a> <a id="entries-instance_method"></a>
- **`@return`** [Array<Entry>] in profile order (see .ordered)

### `limits` [R] <a id="attribute-i-limits"></a> <a id="limits-instance_method"></a>
- **`@return`** [Limits]

## Public Class Methods
### `for(ref)` <a id="method-c-for"></a> <a id="for-class_method"></a>
The profile something names
- **`@param`** `ref` [Profile, HTM::Models::Entity, Integer, String] a profile, or an
entity as HTM::EntityLookup takes it (record, id, name or alias)
- **`@raise`** [HTM::NotFoundError, HTM::EntityError] see HTM::EntityLookup#entity!
- **`@return`** [Profile]

### `of(entity, limits: Limits.current)` <a id="method-c-of"></a> <a id="of-class_method"></a>
The profile of an entity
- **`@param`** `entity` [HTM::Models::Entity] a canonical entity
- **`@param`** `limits` [Limits]
- **`@return`** [Profile]

### `ordered(records, entity_id)` <a id="method-c-ordered"></a> <a id="ordered-class_method"></a>
Entries in profile order: the entity's own first, then those of the entities
merged into it, each oldest first. The order decides which entries are past
the limit, so a merge never displaces the target's own.
- **`@param`** `records` [Array<HTM::Models::ProfileEntry>]
- **`@param`** `entity_id` [Integer] the canonical entity
- **`@return`** [Array<HTM::Models::ProfileEntry>]

### `removed(entity)` <a id="method-c-removed"></a> <a id="removed-class_method"></a>
The entries removed from an entity's profile (soft-deleted), latest removal
first
- **`@param`** `entity` [HTM::Models::Entity] a canonical entity
- **`@return`** [Array<Entry>] each with status :removed

### `statuses(sources, limits:, live:)` <a id="method-c-statuses"></a> <a id="statuses-class_method"></a>
The status of each entry, by position in profile order
- **`@param`** `sources` [Array<Array<Integer>>] each entry's source node ids, in profile order
- **`@param`** `limits` [Limits]
- **`@param`** `live` [Array<Integer>] the source nodes that still count
- **`@return`** [Array<Symbol>] :active, :unsupported or :over_limit

## Public Instance Methods
### `context_block(max_tokens = nil)` <a id="method-i-context_block"></a> <a id="context_block-instance_method"></a>
The profile as the head of a context, within a token budget (see
Context.block)
- **`@param`** `max_tokens` [Integer, nil] the budget; nil for no limit
- **`@return`** [Context::Block]

### `context_entries()` <a id="method-i-context_entries"></a> <a id="context_entries-instance_method"></a>
The entries a context shows: the active ones, by kind (KINDS), each kind in
profile order
- **`@return`** [Array<Entry>]

### `count()` <a id="method-i-count"></a> <a id="count-instance_method"></a>
- **`@return`** [Integer] entries stored, whatever their status

### `counts()` <a id="method-i-counts"></a> <a id="counts-instance_method"></a>
- **`@return`** [Hash] entries stored, how many have each status, and how many can still be added

### `entry(id)` <a id="method-i-entry"></a> <a id="entry-instance_method"></a>
- **`@param`** `id` [Integer]
- **`@return`** [Entry, nil]

### `excess()` <a id="method-i-excess"></a> <a id="excess-instance_method"></a>
- **`@return`** [Integer] entries past the limit

### `full?()` <a id="method-i-full-3F"></a> <a id="full?-instance_method"></a>
- **`@return`** [Boolean] whether another entry would break the limit

### `header()` <a id="method-i-header"></a> <a id="header-instance_method"></a>
- **`@return`** [String] the line a context puts above the entries

### `initialize(entity:, entries:, limits: Limits.current)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `entity` [HTM::Models::Entity]
- **`@param`** `entries` [Array<Entry>]
- **`@param`** `limits` [Limits]
- **`@return`** [Profile] a new instance of Profile

### `room()` <a id="method-i-room"></a> <a id="room-instance_method"></a>
- **`@return`** [Integer] entries that can still be added (0 when full or over the limit)

### `to_context(max_tokens: nil)` <a id="method-i-to_context"></a> <a id="to_context-instance_method"></a>
- **`@param`** `max_tokens` [Integer, nil] see #context_block
- **`@return`** [String] the profile as text; empty when it has no active entry

### `to_h()` <a id="method-i-to_h"></a> <a id="to_h-instance_method"></a>
- **`@return`** [Hash] { entity: { id:, name:, type: }, entries: [Entry#to_h], limits: { max_entries:,
max_entry_length: }, counts: { entries:, active:, unsupported:, over_limit:, room: } }
