# Class HTM::CLI::Files <a id="class-HTM-CLI-Files"></a>

|  |  |
| --- | --- |
| **Inherits** | Thor |
| **Includes** | [HTM::CLI::Group](Group.md) |
| **Defined in** | lib/htm/cli/files.rb |

The file commands (htm files SUBCOMMAND): load markdown files into memory and
keep them in sync

## Public Instance Methods
### `info(path)` <a id="method-i-info"></a> <a id="info-instance_method"></a>
Not documented.

### `invoke_command()` <a id="method-i-invoke_command"></a> <a id="invoke_command-instance_method"></a>
Load --config before the command runs. Thor runs the root command (db, tags,
...) and then the subcommand; ConfigFile.load loads a path once. A setting
HTM's configuration rejects (HTM_JOB__BACKEND=bogus) ends the command with its
message and exit status 1 instead of a backtrace.

### `list()` <a id="method-i-list"></a> <a id="list-instance_method"></a>
Not documented.

### `load(path)` <a id="method-i-load"></a> <a id="load-instance_method"></a>
Not documented.

### `load_dir(path, pattern = "**/*.md")` <a id="method-i-load_dir"></a> <a id="load_dir-instance_method"></a>
Not documented.

### `stats()` <a id="method-i-stats"></a> <a id="stats-instance_method"></a>
Not documented.

### `sync()` <a id="method-i-sync"></a> <a id="sync-instance_method"></a>
Not documented.

### `unload(path)` <a id="method-i-unload"></a> <a id="unload-instance_method"></a>
Not documented.
