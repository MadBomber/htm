# Class HTM::CLI::Robots <a id="class-HTM-CLI-Robots"></a>

|  |  |
| --- | --- |
| **Inherits** | Thor |
| **Includes** | [HTM::CLI::Group](Group.md), [HTM::CLI::MemoryCommand](MemoryCommand.md) |
| **Defined in** | lib/htm/cli/robots.rb |

The robot commands (htm robots SUBCOMMAND): list the robots sharing memory,
and run and inspect the memory maintenance teams

## Constants
### `STATUS_LIMIT` <a id="constant-STATUS_LIMIT"></a> <a id="STATUS_LIMIT-constant"></a>
Shown as "1000+": status stops counting a team's cases here

## Public Instance Methods
### `invoke_command()` <a id="method-i-invoke_command"></a> <a id="invoke_command-instance_method"></a>
Load --config before the command runs. Thor runs the root command (db, tags,
...) and then the subcommand; ConfigFile.load loads a path once.

### `list()` <a id="method-i-list"></a> <a id="list-instance_method"></a>
Not documented.

### `once(*teams)` <a id="method-i-once"></a> <a id="once-instance_method"></a>
Not documented.

### `status(*teams)` <a id="method-i-status"></a> <a id="status-instance_method"></a>
Not documented.

### `work(*teams)` <a id="method-i-work"></a> <a id="work-instance_method"></a>
Not documented.
