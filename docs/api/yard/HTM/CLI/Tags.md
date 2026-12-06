# Class HTM::CLI::Tags <a id="class-HTM-CLI-Tags"></a>

|  |  |
| --- | --- |
| **Inherits** | Thor |
| **Includes** | [HTM::CLI::Group](Group.md), [HTM::CLI::MemoryCommand](MemoryCommand.md) |
| **Defined in** | lib/htm/cli/tags.rb |

The tag commands (htm tags SUBCOMMAND): list and search tags, find the
memories carrying them, and show, export, rebuild and repair the tag hierarchy

## Public Instance Methods
### `cleanup()` <a id="method-i-cleanup"></a> <a id="cleanup-instance_method"></a>
Not documented.

### `export(prefix = nil)` <a id="method-i-export"></a> <a id="export-instance_method"></a>
Not documented.

### `graph(prefix = nil)` <a id="method-i-graph"></a> <a id="graph-instance_method"></a>
Not documented.

### `invoke_command()` <a id="method-i-invoke_command"></a> <a id="invoke_command-instance_method"></a>
Load --config before the command runs. Thor runs the root command (db, tags,
...) and then the subcommand; ConfigFile.load loads a path once. A setting
HTM's configuration rejects (HTM_JOB__BACKEND=bogus) ends the command with its
message and exit status 1 instead of a backtrace.

### `list(prefix = nil)` <a id="method-i-list"></a> <a id="list-instance_method"></a>
Not documented.

### `mermaid(prefix = nil)` <a id="method-i-mermaid"></a> <a id="mermaid-instance_method"></a>
Not documented.

### `nodes(*tags)` <a id="method-i-nodes"></a> <a id="nodes-instance_method"></a>
Not documented.

### `pairs()` <a id="method-i-pairs"></a> <a id="pairs-instance_method"></a>
Not documented.

### `popular()` <a id="method-i-popular"></a> <a id="popular-instance_method"></a>
Not documented.

### `rebuild()` <a id="method-i-rebuild"></a> <a id="rebuild-instance_method"></a>
Not documented.

### `restore_plurals(prefix = nil)` <a id="method-i-restore_plurals"></a> <a id="restore_plurals-instance_method"></a>
Not documented.

### `search(query)` <a id="method-i-search"></a> <a id="search-instance_method"></a>
Not documented.

### `svg(prefix = nil)` <a id="method-i-svg"></a> <a id="svg-instance_method"></a>
Not documented.

### `topic(topic)` <a id="method-i-topic"></a> <a id="topic-instance_method"></a>
Not documented.

### `tree(prefix = nil)` <a id="method-i-tree"></a> <a id="tree-instance_method"></a>
Not documented.
