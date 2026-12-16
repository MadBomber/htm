# Module HTM::ProfileMemory <a id="module-HTM-ProfileMemory"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/profile_memory.rb |

HTM's profile API: the short list of durable statements kept about one entity
(see HTM::Profile), read, written and placed in a context. Mixed into HTM;
relies on the host's @robot_id and #update_robot_activity.

An entity is named as everywhere else: by its name, one of its aliases, its id
or its HTM::Models::Entity, and always resolves to the canonical entity. There
is one profile per entity, shared by every robot. Answers are plain Hashes.

Every write goes through HTM::Profile::Writer, which refuses one that breaks a
rule with an HTM::ProfileError saying why.

## Public Instance Methods
### `profile(entity, type: nil, removed: false)` <a id="method-i-profile"></a> <a id="profile-instance_method"></a>
An entity's profile
- **`@param`** `entity` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `type` [String, Symbol, nil] entity type, for a name several types share
- **`@param`** `removed` [Boolean] also list the entries removed from the profile, under :removed
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@return`** [Hash] { entity: { id:, name:, type: }, entries: [entry], limits: { max_entries:,
max_entry_length: }, counts: { entries:, active:, unsupported:, over_limit:, room: } }; an
entry is { id:, entity_id:, kind:, content:, source_node_ids:, forgotten_source_ids:,
status:, robot_id:, created_at:, updated_at: } with status :active, :unsupported (none of
its sources is an active node) or :over_limit (past max_entries); only :active entries
go into a context. The entity's own entries come first, then those of entities merged into it.

**`@example`**
```ruby
htm.profile("Maria Okafor")[:entries].map { [it[:kind], it[:content]] }
```

### `profile_add(entity, kind:, content:, sources: [], type: nil)` <a id="method-i-profile_add"></a> <a id="profile_add-instance_method"></a>
Add an entry to an entity's profile
- **`@param`** `entity` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `kind` [String, Symbol] identity, attribute, relationship or instruction
- **`@param`** `content` [String] the statement: true for months, stated and not guessed,
written with names and not pronouns; stored on one line
- **`@param`** `sources` [Array<Integer>] ids of the nodes it comes from; an instruction
needs at least one (it is recorded only when it was explicitly given)
- **`@param`** `type` [String, Symbol, nil] entity type, for a name several types share
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@raise`** [ProfileError] when the write breaks a rule: unknown kind, empty or too long
content, full profile, duplicate, unknown source, instruction without a source
- **`@return`** [Hash] the entry (see #profile)

**`@example`**
```ruby
node_id = htm.remember("Maria asked for measurements in metric units, always")
htm.profile_add("Maria Okafor", kind: :instruction, content: "Give measurements in metric units", sources: [node_id])
```

### `profile_context(entity, max_tokens: nil, type: nil)` <a id="method-i-profile_context"></a> <a id="profile_context-instance_method"></a>
An entity's profile as the text that goes at the head of a context: one header
line, then one line per active entry, by kind. To get it together with the
memories in working memory, pass the entity to WorkingMemory#assemble_context
as profile:.
- **`@param`** `entity` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `max_tokens` [Integer, nil] cut to whole entries that fit; nil for no limit
- **`@param`** `type` [String, Symbol, nil] entity type, for a name several types share
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@return`** [String] empty when the profile has no active entry

**`@example`**
```ruby
htm.profile_context("Maria Okafor")
# => "Profile of Maria Okafor (person), recalled from memory:\n- IDENTITY: Maria Okafor is ..."
htm.working_memory.assemble_context(strategy: :balanced, profile: "Maria Okafor")
```

### `profile_edit(entry_id, content: nil, kind: nil, sources: nil)` <a id="method-i-profile_edit"></a> <a id="profile_edit-instance_method"></a>
Change an entry of a profile. What is not given stays as it is.
- **`@param`** `entry_id` [Integer] the entry's id (see #profile)
- **`@param`** `content` [String, nil] the new statement
- **`@param`** `kind` [String, Symbol, nil] the new kind
- **`@param`** `sources` [Array<Integer>, nil] the nodes it comes from, replacing the stored ones
- **`@raise`** [ValidationError] for an entry_id that is not a positive Integer
- **`@raise`** [NotFoundError] when no profile holds such an entry
- **`@raise`** [ProfileError] as for #profile_add
- **`@return`** [Hash] the entry (see #profile)

**`@example`**
```ruby
htm.profile_edit(12, content: "Maria Okafor is a structural engineer in Abuja", sources: [88])
```

### `profile_remove(entry_id)` <a id="method-i-profile_remove"></a> <a id="profile_remove-instance_method"></a>
Remove an entry from its profile. A soft delete: #profile_restore undoes it.
- **`@param`** `entry_id` [Integer] the entry's id (see #profile)
- **`@raise`** [ValidationError] for an entry_id that is not a positive Integer
- **`@raise`** [NotFoundError] when no profile holds such an entry
- **`@return`** [Hash] the entry as it was, with status :removed

**`@example`**
```ruby
htm.profile_remove(12)
```

### `profile_restore(entry_id)` <a id="method-i-profile_restore"></a> <a id="profile_restore-instance_method"></a>
Put a removed entry back into its profile
- **`@param`** `entry_id` [Integer] the entry's id (see #profile with removed: true)
- **`@raise`** [ValidationError] for an entry_id that is not a positive Integer
- **`@raise`** [NotFoundError] when there is no such entry, or its entity was deleted
- **`@raise`** [ProfileError] when the profile is full or already says the same
- **`@return`** [Hash] the entry (see #profile)

**`@example`**
```ruby
htm.profile_restore(12)
```
