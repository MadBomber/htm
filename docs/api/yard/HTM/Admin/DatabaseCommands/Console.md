# Class HTM::Admin::DatabaseCommands::Console <a id="class-HTM-Admin-DatabaseCommands-Console"></a>

|  |  |
| --- | --- |
| **Inherits** | Admin::Console |
| **Defined in** | lib/htm/admin/database_commands.rb |

The `asgard db ...` commands that ask before they destroy anything

**`@example`**
```ruby
HTM::Admin::DatabaseCommands::Console.new(input: StringIO.new("yes\n")).purge_all
```

## Constants
### `LONG_RUNNING` <a id="constant-LONG_RUNNING"></a> <a id="LONG_RUNNING-constant"></a>
Not documented.

## Public Instance Methods
### `drop()` <a id="method-i-drop"></a> <a id="drop-instance_method"></a>
Drop all HTM tables, asking first
- **`@return`** [Symbol, nil] :dropped, nil when cancelled

### `purge_all()` <a id="method-i-purge_all"></a> <a id="purge_all-instance_method"></a>
Report what would be purged, ask, then purge
- **`@return`** [Hash, nil] rows deleted per kind, nil when nothing was purged

### `rebuild_embeddings()` <a id="method-i-rebuild_embeddings"></a> <a id="rebuild_embeddings-instance_method"></a>
Clear every embedding and regenerate them all, after confirmation
- **`@return`** [Hash, nil] { ok:, failed: } or nil when aborted

### `rebuild_propositions()` <a id="method-i-rebuild_propositions"></a> <a id="rebuild_propositions-instance_method"></a>
Delete every proposition node and extract them all again, after confirmation
- **`@return`** [Hash, nil] { ok:, failed:, created: } or nil when aborted

### `reset()` <a id="method-i-reset"></a> <a id="reset-instance_method"></a>
Drop all HTM tables and set the schema up again, asking first
- **`@return`** [Symbol, nil] :reset, nil when cancelled
