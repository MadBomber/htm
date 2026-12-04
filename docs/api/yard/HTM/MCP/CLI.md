# Module HTM::MCP::CLI <a id="module-HTM-MCP-CLI"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/mcp/cli.rb |

CLI commands for htm_mcp executable

## Public Class Methods
### `apply_config(config)` <a id="method-c-apply_config"></a> <a id="apply_config-class_method"></a>
Not documented.

### `apply_section(config, section_name, values)` <a id="method-c-apply_section"></a> <a id="apply_section-class_method"></a>
Not documented.

### `check_database_config!()` <a id="method-c-check_database_config-21"></a> <a id="check_database_config!-class_method"></a>
Not documented.

### `check_migration_status()` <a id="method-c-check_migration_status"></a> <a id="check_migration_status-class_method"></a>
Not documented.

### `command?(arg)` <a id="method-c-command-3F"></a> <a id="command?-class_method"></a>
- **`@return`** [Boolean]

### `deep_merge(base, override)` <a id="method-c-deep_merge"></a> <a id="deep_merge-class_method"></a>
Not documented.

### `extract_dbname(url_or_name)` <a id="method-c-extract_dbname"></a> <a id="extract_dbname-class_method"></a>
Not documented.

### `handle_config_option(args)` <a id="method-c-handle_config_option"></a> <a id="handle_config_option-class_method"></a>
Handle -c / --config option, modifying args in place Returns true if config
was loaded, nil otherwise

### `load_config_file(path)` <a id="method-c-load_config_file"></a> <a id="load_config_file-class_method"></a>
Not documented.

### `load_htm_tasks()` <a id="method-c-load_htm_tasks"></a> <a id="load_htm_tasks-class_method"></a>
Load asgard and HTM's task files into its Tasks class

**@return** [Class] Tasks

### `output_default_config()` <a id="method-c-output_default_config"></a> <a id="output_default_config-class_method"></a>
Not documented.

### `print_error_suggestion(error_message)` <a id="method-c-print_error_suggestion"></a> <a id="print_error_suggestion-class_method"></a>
Not documented.

### `print_help()` <a id="method-c-print_help"></a> <a id="print_help-class_method"></a>
Not documented.

### `run(args)` <a id="method-c-run"></a> <a id="run-class_method"></a>
Not documented.

### `require_asgard()` <a id="method-c-require_asgard"></a> <a id="require_asgard-class_method"></a>
Require the asgard gem, or exit with how to install it

### `run_tasks(args)` <a id="method-c-run_tasks"></a> <a id="run_tasks-class_method"></a>
Run HTM's asgard tasks (lib/htm/loki/*.loki) without a .loki file: `htm_mcp tasks db stats` runs what `asgard db stats` runs in a project that imports them. No arguments lists the tasks.

**@param** `args` [Array<String>] The asgard command line

**@return** [Object] the task's result

### `run_setup()` <a id="method-c-run_setup"></a> <a id="run_setup-class_method"></a>
Not documented.

### `run_stats()` <a id="method-c-run_stats"></a> <a id="run_stats-class_method"></a>
Not documented.

### `run_verify()` <a id="method-c-run_verify"></a> <a id="run_verify-class_method"></a>
Not documented.

### `suggestion_lines_for(msg)` <a id="method-c-suggestion_lines_for"></a> <a id="suggestion_lines_for-class_method"></a>
Not documented.
