# Class HTM::CLI::Enrich <a id="class-HTM-CLI-Enrich"></a>

|  |  |
| --- | --- |
| **Inherits** | Thor |
| **Includes** | [HTM::CLI::Group](Group.md) |
| **Defined in** | lib/htm/cli/enrich.rb |

The enrichment commands (htm enrich SUBCOMMAND): embeddings, tags, entities
and propositions

## Public Instance Methods
### `clear_all()` <a id="method-i-clear_all"></a> <a id="clear_all-instance_method"></a>
Not documented.

### `failed()` <a id="method-i-failed"></a> <a id="failed-instance_method"></a>
Not documented.

### `invoke_command()` <a id="method-i-invoke_command"></a> <a id="invoke_command-instance_method"></a>
Load --config before the command runs. Thor runs the root command (db, tags,
...) and then the subcommand; ConfigFile.load loads a path once. A setting
HTM's configuration rejects (HTM_JOB__BACKEND=bogus) ends the command with its
message and exit status 1 instead of a backtrace.

### `process_all()` <a id="method-i-process_all"></a> <a id="process_all-instance_method"></a>
Not documented.

### `process_embeddings()` <a id="method-i-process_embeddings"></a> <a id="process_embeddings-instance_method"></a>
Not documented.

### `process_entities()` <a id="method-i-process_entities"></a> <a id="process_entities-instance_method"></a>
Not documented.

### `process_propositions()` <a id="method-i-process_propositions"></a> <a id="process_propositions-instance_method"></a>
Not documented.

### `process_tags()` <a id="method-i-process_tags"></a> <a id="process_tags-instance_method"></a>
Not documented.

### `reprocess_embeddings()` <a id="method-i-reprocess_embeddings"></a> <a id="reprocess_embeddings-instance_method"></a>
Not documented.

### `stats()` <a id="method-i-stats"></a> <a id="stats-instance_method"></a>
Not documented.
