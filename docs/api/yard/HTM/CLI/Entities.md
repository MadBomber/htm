# Class HTM::CLI::Entities <a id="class-HTM-CLI-Entities"></a>

|  |  |
| --- | --- |
| **Inherits** | Thor |
| **Includes** | [HTM::CLI::Group](Group.md), [HTM::CLI::MemoryCommand](MemoryCommand.md) |
| **Defined in** | lib/htm/cli/entities.rb |

The entity commands (htm entities SUBCOMMAND): list and describe the entities
memory mentions, find the memories about one, correct them by hand (add,
remove, merge, unmerge, alias), draw them and extract them again

## Constants
### `NAMING` <a id="constant-NAMING"></a> <a id="NAMING-constant"></a>
How every command reads its NAME argument

## Public Class Methods
### `type_option()` <a id="method-c-type_option"></a> <a id="type_option-class_method"></a>
--type for the next command, which names one entity

## Public Instance Methods
### `add(id, name)` <a id="method-i-add"></a> <a id="add-instance_method"></a>
Not documented.

### `alias(name, other_name)` <a id="method-i-alias"></a> <a id="alias-instance_method"></a>
Not documented.

### `delete(name)` <a id="method-i-delete"></a> <a id="delete-instance_method"></a>
Not documented.

### `graph(name = nil)` <a id="method-i-graph"></a> <a id="graph-instance_method"></a>
Not documented.

### `invoke_command()` <a id="method-i-invoke_command"></a> <a id="invoke_command-instance_method"></a>
Load --config before the command runs. Thor runs the root command (db, tags,
...) and then the subcommand; ConfigFile.load loads a path once. A setting
HTM's configuration rejects (HTM_JOB__BACKEND=bogus) ends the command with its
message and exit status 1 instead of a backtrace.

### `list()` <a id="method-i-list"></a> <a id="list-instance_method"></a>
Not documented.

### `merge(from, into)` <a id="method-i-merge"></a> <a id="merge-instance_method"></a>
Not documented.

### `nodes(name)` <a id="method-i-nodes"></a> <a id="nodes-instance_method"></a>
Not documented.

### `rebuild()` <a id="method-i-rebuild"></a> <a id="rebuild-instance_method"></a>
Not documented.

### `related(name)` <a id="method-i-related"></a> <a id="related-instance_method"></a>
Not documented.

### `remove(id, name)` <a id="method-i-remove"></a> <a id="remove-instance_method"></a>
Not documented.

### `report(name)` <a id="method-i-report"></a> <a id="report-instance_method"></a>
Not documented.

### `show(name)` <a id="method-i-show"></a> <a id="show-instance_method"></a>
Not documented.

### `unmerge(name)` <a id="method-i-unmerge"></a> <a id="unmerge-instance_method"></a>
Not documented.
