# Module HTM::Profile::Writer <a id="module-HTM-Profile-Writer"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/profile/writer.rb |

The one way a profile changes. Every write runs in a transaction that locks
the entity's row, reads the profile under the lock and checks
HTM::Profile::Rules, so two writers cannot fill the last place twice.
HTM#profile_add and its siblings and the profile_keeper robot team both write
through here.

**`@example`**
```ruby
maria = HTM::EntityLookup.find!('Maria Okafor')
entry = HTM::Profile::Writer.add(maria, kind: :instruction, content: 'Give measurements in metric units', sources: [42])
HTM::Profile::Writer.edit(entry.id, content: 'Give measurements in SI units')
HTM::Profile::Writer.remove(entry.id)
```

## Public Class Methods
### `add(entity, kind:, content:, sources: [], robot_id: nil)` <a id="method-c-add"></a> <a id="add-class_method"></a>
Add an entry to an entity's profile
- **`@param`** `entity` [HTM::Models::Entity] a canonical entity
- **`@param`** `kind` [String, Symbol] one of HTM::Profile::KINDS
- **`@param`** `content` [String] the statement
- **`@param`** `sources` [Array<Integer>] ids of the nodes it comes from
- **`@param`** `robot_id` [Integer, nil] the robot writing it
- **`@raise`** [HTM::ProfileError] when a rule is broken (see Rules)
- **`@return`** [Entry]

### `clear(entity)` <a id="method-c-clear"></a> <a id="clear-class_method"></a>
Remove every entry of an entity's profile (soft deletes), as HTM#forget_entity
does
- **`@param`** `entity` [HTM::Models::Entity] a canonical entity
- **`@return`** [Array<Integer>] ids of the entries removed

### `edit(entry_id, content: nil, kind: nil, sources: nil, cite: [])` <a id="method-c-edit"></a> <a id="edit-class_method"></a>
Change an entry. What is not given stays as it is.
- **`@param`** `entry_id` [Integer]
- **`@param`** `content` [String, nil] the new statement
- **`@param`** `kind` [String, Symbol, nil] the new kind
- **`@param`** `sources` [Array<Integer>, nil] the nodes it comes from, replacing the stored ones
- **`@param`** `cite` [Array<Integer>] nodes added to the ones it comes from
- **`@raise`** [HTM::NotFoundError] when no profile holds such an entry
- **`@raise`** [HTM::ProfileError] when a rule is broken (see Rules)
- **`@return`** [Entry]

### `find!(entry_id)` <a id="method-c-find-21"></a> <a id="find!-class_method"></a>
- **`@raise`** [HTM::NotFoundError]
- **`@return`** [HTM::Models::ProfileEntry] an entry that is part of a profile

### `locked(entity)` <a id="method-c-locked"></a> <a id="locked-class_method"></a>
Runs the block with the entity's profile, read while the entity's row is
locked, and returns the entry whose id the block gives
- **`@param`** `entity` [HTM::Models::Entity] a canonical entity
- **`@return`** [Entry] the entry as the profile has it afterwards
- **`@yieldparam`** `profile` [Profile]
- **`@yieldreturn`** [Integer] id of the entry written

### `model()` <a id="method-c-model"></a> <a id="model-class_method"></a>
-- helpers -------------------------------------------------------------

### `owner(record)` <a id="method-c-owner"></a> <a id="owner-class_method"></a>
- **`@param`** `record` [HTM::Models::ProfileEntry]
- **`@raise`** [HTM::NotFoundError] when that entity was deleted
- **`@return`** [HTM::Models::Entity] the canonical entity whose profile holds the entry

### `remove(entry_id)` <a id="method-c-remove"></a> <a id="remove-class_method"></a>
Remove an entry from its profile: a soft delete, undone by .restore
- **`@param`** `entry_id` [Integer]
- **`@raise`** [HTM::NotFoundError] when no profile holds such an entry
- **`@return`** [Entry] the entry, with status :removed

### `restore(entry_id)` <a id="method-c-restore"></a> <a id="restore-class_method"></a>
Put a removed entry back
- **`@param`** `entry_id` [Integer]
- **`@raise`** [HTM::NotFoundError] when there is no such entry, or its entity is gone
- **`@raise`** [HTM::ProfileError] when the profile is full or already says the same
- **`@return`** [Entry]

### `revised_content(record, content, limits)` <a id="method-c-revised_content"></a> <a id="revised_content-class_method"></a>
- **`@param`** `record` [HTM::Models::ProfileEntry]
- **`@param`** `content` [String, nil] the new statement; nil keeps the stored one
- **`@param`** `limits` [Profile::Limits]
- **`@raise`** [HTM::ProfileError] see Rules.content!
- **`@return`** [String] the entry's content after an edit, checked

### `revised_sources(record, sources, cite)` <a id="method-c-revised_sources"></a> <a id="revised_sources-class_method"></a>
- **`@param`** `record` [HTM::Models::ProfileEntry]
- **`@param`** `sources` [Array<Integer>, nil] replace the stored sources; nil keeps them
- **`@param`** `cite` [Array<Integer>] added to them
- **`@raise`** [HTM::ProfileError] see Rules.sources!
- **`@return`** [Array<Integer>] the entry's sources after an edit, checked
