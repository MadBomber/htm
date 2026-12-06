# Class HTM::CLI::WorkingMemory <a id="class-HTM-CLI-WorkingMemory"></a>

|  |  |
| --- | --- |
| **Inherits** | Thor |
| **Includes** | [HTM::CLI::Group](Group.md), [HTM::CLI::MemoryCommand](MemoryCommand.md) |
| **Defined in** | lib/htm/cli/working_memory.rb |

The working memory commands (htm wm SUBCOMMAND): a robot's active context, as
it built up over earlier runs and MCP sessions

## Public Instance Methods
### `clear()` <a id="method-i-clear"></a> <a id="clear-instance_method"></a>
Not documented.

### `context()` <a id="method-i-context"></a> <a id="context-instance_method"></a>
Not documented.

### `invoke_command()` <a id="method-i-invoke_command"></a> <a id="invoke_command-instance_method"></a>
Load --config before the command runs. Thor runs the root command (db, tags,
...) and then the subcommand; ConfigFile.load loads a path once. A setting
HTM's configuration rejects (HTM_JOB__BACKEND=bogus) ends the command with its
message and exit status 1 instead of a backtrace.

### `list()` <a id="method-i-list"></a> <a id="list-instance_method"></a>
Not documented.
