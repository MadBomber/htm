# Module HTM::CLI::Group <a id="module-HTM-CLI-Group"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/cli/group.rb |

Mixed into every HTM::CLI command class: the shared helpers, a non-zero exit
status on failure, and the -c/--config option.

## Public Instance Methods
### `invoke_command()` <a id="method-i-invoke_command"></a> <a id="invoke_command-instance_method"></a>
Load --config before the command runs. Thor runs the root command (db, tags,
...) and then the subcommand; ConfigFile.load loads a path once. A setting
HTM's configuration rejects (HTM_JOB__BACKEND=bogus) ends the command with its
message and exit status 1 instead of a backtrace.
