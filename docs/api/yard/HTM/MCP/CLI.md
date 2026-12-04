# Module HTM::MCP::CLI <a id="module-HTM-MCP-CLI"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/mcp/cli.rb |

CLI commands for htm_mcp executable

## Constants
### `COMMANDS` <a id="constant-COMMANDS"></a> <a id="COMMANDS-constant"></a>
Commands that take no arguments, by name, and the method each runs

### `CONFIG_SECTIONS` <a id="constant-CONFIG_SECTIONS"></a> <a id="CONFIG_SECTIONS-constant"></a>
Nested config sections a config file may set

### `MIGRATION_RULE` <a id="constant-MIGRATION_RULE"></a> <a id="MIGRATION_RULE-constant"></a>
Not documented.

### `SERVER_COMMANDS` <a id="constant-SERVER_COMMANDS"></a> <a id="SERVER_COMMANDS-constant"></a>
Commands that start the server; 'stdio' is accepted for compatibility with MCP
clients that pass it as an argument

## Public Class Methods
### `applied_migration_versions()` <a id="method-c-applied_migration_versions"></a> <a id="applied_migration_versions-class_method"></a>
Versions recorded in schema_migrations; none when the table is missing

### `apply_config(config)` <a id="method-c-apply_config"></a> <a id="apply_config-class_method"></a>
Not documented.

### `apply_scalars(htm_config, config)` <a id="method-c-apply_scalars"></a> <a id="apply_scalars-class_method"></a>
Top-level settings: week_start, connection_timeout and log_level when given,
telemetry_enabled when not nil (false turns it off)

### `apply_section(config, section_name, values)` <a id="method-c-apply_section"></a> <a id="apply_section-class_method"></a>
Not documented.

### `apply_settings(htm_config, config)` <a id="method-c-apply_settings"></a> <a id="apply_settings-class_method"></a>
Copy a config hash's sections and top-level scalars onto HTM's config

### `assign_values(target, values)` <a id="method-c-assign_values"></a> <a id="assign_values-class_method"></a>
Call target.key = value for each non-nil value

### `available_migrations(migrations_path = File.expand_path('../../../db/migrate', __dir__))` <a id="method-c-available_migrations"></a> <a id="available_migrations-class_method"></a>
Migration files under db/migrate as { version:, name: }, oldest first

### `check_database_config!()` <a id="method-c-check_database_config-21"></a> <a id="check_database_config!-class_method"></a>
Not documented.

### `check_migration_status()` <a id="method-c-check_migration_status"></a> <a id="check_migration_status-class_method"></a>
Print each migration's status; returns the number pending

### `command?(arg)` <a id="method-c-command-3F"></a> <a id="command?-class_method"></a>
- **`@return`** [Boolean]

### `config_for_env(config_data, env)` <a id="method-c-config_for_env"></a> <a id="config_for_env-class_method"></a>
The defaults section merged with the environment's overrides

### `deep_merge(base, override)` <a id="method-c-deep_merge"></a> <a id="deep_merge-class_method"></a>
Not documented.

### `exit_with(*lines)` <a id="method-c-exit_with"></a> <a id="exit_with-class_method"></a>
Warn each line, then exit with status 1

### `exit_with_backtrace(error)` <a id="method-c-exit_with_backtrace"></a> <a id="exit_with_backtrace-class_method"></a>
Warn the error's backtrace when DEBUG is set, then exit with status 1

### `extract_dbname(url_or_name)` <a id="method-c-extract_dbname"></a> <a id="extract_dbname-class_method"></a>
Not documented.

### `fail_with_error(heading, error)` <a id="method-c-fail_with_error"></a> <a id="fail_with_error-class_method"></a>
Report a failed command with a fix-it suggestion, then exit with status 1

### `handle_config_option(args)` <a id="method-c-handle_config_option"></a> <a id="handle_config_option-class_method"></a>
Handle -c / --config option, modifying args in place Returns true if config
was loaded, nil otherwise

### `load_config_file(path)` <a id="method-c-load_config_file"></a> <a id="load_config_file-class_method"></a>
Not documented.

### `load_htm_tasks()` <a id="method-c-load_htm_tasks"></a> <a id="load_htm_tasks-class_method"></a>
Load asgard and HTM's task files into its Tasks class
- **`@return`** [Class] Tasks

### `memory_counts()` <a id="method-c-memory_counts"></a> <a id="memory_counts-class_method"></a>
Record counts across memory plus the database's size

### `migration_entry(file)` <a id="method-c-migration_entry"></a> <a id="migration_entry-class_method"></a>
Not documented.

### `migration_line(migration, applied_versions)` <a id="method-c-migration_line"></a> <a id="migration_line-class_method"></a>
"+ name" for an applied migration, "- name" for a pending one

### `output_default_config()` <a id="method-c-output_default_config"></a> <a id="output_default_config-class_method"></a>
Not documented.

### `print_error_suggestion(error_message)` <a id="method-c-print_error_suggestion"></a> <a id="print_error_suggestion-class_method"></a>
Not documented.

### `print_heading(title)` <a id="method-c-print_heading"></a> <a id="print_heading-class_method"></a>
Print a title underlined with "=" and followed by a blank line

### `print_help()` <a id="method-c-print_help"></a> <a id="print_help-class_method"></a>
Not documented.

### `print_migration_status(migrations, applied_versions)` <a id="method-c-print_migration_status"></a> <a id="print_migration_status-class_method"></a>
Print the migration list and counts; returns the number pending

### `print_no_migrations()` <a id="method-c-print_no_migrations"></a> <a id="print_no_migrations-class_method"></a>
Report that there are no migration files; returns 0 pending

### `print_version()` <a id="method-c-print_version"></a> <a id="print_version-class_method"></a>
Not documented.

### `read_config_yaml(path)` <a id="method-c-read_config_yaml"></a> <a id="read_config_yaml-class_method"></a>
A YAML config file as a symbol-keyed hash (empty when the file is)

### `require_asgard()` <a id="method-c-require_asgard"></a> <a id="require_asgard-class_method"></a>
Require the asgard gem, or exit with how to install it

### `run(args)` <a id="method-c-run"></a> <a id="run-class_method"></a>
Run the command line; returns false when the server should start

### `run_command(command, rest)` <a id="method-c-run_command"></a> <a id="run_command-class_method"></a>
Run a non-server command, or exit when it is unknown

### `run_setup()` <a id="method-c-run_setup"></a> <a id="run_setup-class_method"></a>
Not documented.

### `run_stats()` <a id="method-c-run_stats"></a> <a id="run_stats-class_method"></a>
Not documented.

### `run_tasks(args)` <a id="method-c-run_tasks"></a> <a id="run_tasks-class_method"></a>
Run HTM's asgard tasks (lib/htm/loki/*.loki) without a .loki file: `htm_mcp
tasks db stats` runs what `asgard db stats` runs in a project that imports
them. No arguments lists the tasks.
- **`@param`** `args` [Array<String>] The asgard command line
- **`@return`** [Object] the task's result

### `run_verify()` <a id="method-c-run_verify"></a> <a id="run_verify-class_method"></a>
Not documented.

### `stats_lines(counts)` <a id="method-c-stats_lines"></a> <a id="stats_lines-class_method"></a>
The stats report's lines for memory_counts

### `suggestion_lines_for(msg)` <a id="method-c-suggestion_lines_for"></a> <a id="suggestion_lines_for-class_method"></a>
Fix-it lines for a downcased database error message

### `unknown_command!(command)` <a id="method-c-unknown_command-21"></a> <a id="unknown_command!-class_method"></a>
Not documented.

### `warn_pending_migrations(pending)` <a id="method-c-warn_pending_migrations"></a> <a id="warn_pending_migrations-class_method"></a>
Print a blank line, plus a warning when migrations are pending
