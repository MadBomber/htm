# Class HTM::CLI::Db <a id="class-HTM-CLI-Db"></a>

|  |  |
| --- | --- |
| **Inherits** | Thor |
| **Includes** | [HTM::CLI::Group](Group.md) |
| **Defined in** | lib/htm/cli/db.rb |

The database commands (htm db SUBCOMMAND): create, set up, migrate, inspect
and reset it

## Public Instance Methods
### `console()` <a id="method-i-console"></a> <a id="console-instance_method"></a>
Not documented.

### `create()` <a id="method-i-create"></a> <a id="create-instance_method"></a>
Not documented.

### `drop()` <a id="method-i-drop"></a> <a id="drop-instance_method"></a>
Not documented.

### `info()` <a id="method-i-info"></a> <a id="info-instance_method"></a>
Not documented.

### `invoke_command()` <a id="method-i-invoke_command"></a> <a id="invoke_command-instance_method"></a>
Load --config before the command runs. Thor runs the root command (db, tags,
...) and then the subcommand; ConfigFile.load loads a path once. A setting
HTM's configuration rejects (HTM_JOB__BACKEND=bogus) ends the command with its
message and exit status 1 instead of a backtrace.

### `migrate()` <a id="method-i-migrate"></a> <a id="migrate-instance_method"></a>
Not documented.

### `purge_all()` <a id="method-i-purge_all"></a> <a id="purge_all-instance_method"></a>
Not documented.

### `rebuild_embeddings()` <a id="method-i-rebuild_embeddings"></a> <a id="rebuild_embeddings-instance_method"></a>
Not documented.

### `rebuild_propositions()` <a id="method-i-rebuild_propositions"></a> <a id="rebuild_propositions-instance_method"></a>
Not documented.

### `reset()` <a id="method-i-reset"></a> <a id="reset-instance_method"></a>
Not documented.

### `schema_dump()` <a id="method-i-schema_dump"></a> <a id="schema_dump-instance_method"></a>
Not documented.

### `schema_load()` <a id="method-i-schema_load"></a> <a id="schema_load-instance_method"></a>
Not documented.

### `seed()` <a id="method-i-seed"></a> <a id="seed-instance_method"></a>
Not documented.

### `setup()` <a id="method-i-setup"></a> <a id="setup-instance_method"></a>
Not documented.

### `stats()` <a id="method-i-stats"></a> <a id="stats-instance_method"></a>
Not documented.

### `status()` <a id="method-i-status"></a> <a id="status-instance_method"></a>
Not documented.

### `verify()` <a id="method-i-verify"></a> <a id="verify-instance_method"></a>
Not documented.
