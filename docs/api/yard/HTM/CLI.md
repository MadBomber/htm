# Class HTM::CLI <a id="class-HTM-CLI"></a>

|  |  |
| --- | --- |
| **Inherits** | Thor |
| **Includes** | [HTM::CLI::Group](CLI/Group.md), [HTM::CLI::MemoryCommand](CLI/MemoryCommand.md) |
| **Defined in** | lib/htm/cli.rb, lib/htm/cli/db.rb, lib/htm/cli/tags.rb, lib/htm/cli/files.rb, lib/htm/cli/group.rb, lib/htm/cli/enrich.rb, lib/htm/cli/memory.rb, lib/htm/cli/robots.rb, lib/htm/cli/support.rb, lib/htm/cli/entities.rb, lib/htm/cli/config_file.rb, lib/htm/cli/environment.rb, lib/htm/cli/memory_command.rb, lib/htm/cli/working_memory.rb, lib/htm/cli/error_suggestion.rb |

The memory commands at the root of the CLI (htm recall, htm remember, ...):
search, store, inspect and forget memories as a robot

## Constants
### `ENVIRONMENT_HELP` <a id="constant-ENVIRONMENT_HELP"></a> <a id="ENVIRONMENT_HELP-constant"></a>
The configuration environment variables, for `htm env`. Each names a key in
lib/htm/config/defaults.yml (test/cli_test.rb checks).

### `EVENT_TIME_OPTIONS` <a id="constant-EVENT_TIME_OPTIONS"></a> <a id="EVENT_TIME_OPTIONS-constant"></a>
htm remember's event-time options, passed on to HTM#remember

### `STATUSES` <a id="constant-STATUSES"></a> <a id="STATUSES-constant"></a>
Epistemic statuses (HTM::Epistemics::STATUSES; a literal, the CLI loads before
HTM)

## Public Instance Methods
### `config()` <a id="method-i-config"></a> <a id="config-instance_method"></a>
Not documented.

### `confirm(id)` <a id="method-i-confirm"></a> <a id="confirm-instance_method"></a>
Not documented.

### `deleted()` <a id="method-i-deleted"></a> <a id="deleted-instance_method"></a>
Not documented.

### `env()` <a id="method-i-env"></a> <a id="env-instance_method"></a>
Not documented.

### `first_mention(*words)` <a id="method-i-first_mention"></a> <a id="first_mention-instance_method"></a>
Not documented.

### `forget(*ids)` <a id="method-i-forget"></a> <a id="forget-instance_method"></a>
Not documented.

### `invoke_command()` <a id="method-i-invoke_command"></a> <a id="invoke_command-instance_method"></a>
Load --config before the command runs. Thor runs the root command (db, tags,
...) and then the subcommand; ConfigFile.load loads a path once. A setting
HTM's configuration rejects (HTM_JOB__BACKEND=bogus) ends the command with its
message and exit status 1 instead of a backtrace.

### `mcp()` <a id="method-i-mcp"></a> <a id="mcp-instance_method"></a>
Not documented.

### `propositions(*words)` <a id="method-i-propositions"></a> <a id="propositions-instance_method"></a>
Not documented.

### `purge()` <a id="method-i-purge"></a> <a id="purge-instance_method"></a>
Not documented.

### `recall(*words)` <a id="method-i-recall"></a> <a id="recall-instance_method"></a>
Not documented.

### `related(id)` <a id="method-i-related"></a> <a id="related-instance_method"></a>
Not documented.

### `remember(*words)` <a id="method-i-remember"></a> <a id="remember-instance_method"></a>
Not documented.

### `restore(*ids)` <a id="method-i-restore"></a> <a id="restore-instance_method"></a>
Not documented.

### `show(id)` <a id="method-i-show"></a> <a id="show-instance_method"></a>
Not documented.

### `stats()` <a id="method-i-stats"></a> <a id="stats-instance_method"></a>
Not documented.

### `tag(id, *tags)` <a id="method-i-tag"></a> <a id="tag-instance_method"></a>
Not documented.

### `timeline(*words)` <a id="method-i-timeline"></a> <a id="timeline-instance_method"></a>
Not documented.

### `untag(id, tag)` <a id="method-i-untag"></a> <a id="untag-instance_method"></a>
Not documented.

### `version()` <a id="method-i-version"></a> <a id="version-instance_method"></a>
Not documented.
