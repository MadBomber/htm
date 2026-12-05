# Module HTM::CLI::ConfigFile <a id="module-HTM-CLI-ConfigFile"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/cli/config_file.rb |

Applies a YAML config file (the -c/--config option) to HTM.config: its
defaults section merged with the current environment's section.

## Constants
### `SECTIONS` <a id="constant-SECTIONS"></a> <a id="SECTIONS-constant"></a>
Nested config sections a config file may set

## Public Class Methods
### `apply(config)` <a id="method-c-apply"></a> <a id="apply-class_method"></a>
Not documented.

### `apply_scalars(htm_config, config)` <a id="method-c-apply_scalars"></a> <a id="apply_scalars-class_method"></a>
Top-level settings: week_start, connection_timeout and log_level when given,
telemetry_enabled when not nil (false turns it off)

### `apply_section(htm_config, name, values)` <a id="method-c-apply_section"></a> <a id="apply_section-class_method"></a>
Not documented.

### `assign_values(target, values)` <a id="method-c-assign_values"></a> <a id="assign_values-class_method"></a>
Call target.key = value for each non-nil value

### `deep_merge(base, override)` <a id="method-c-deep_merge"></a> <a id="deep_merge-class_method"></a>
Not documented.

### `for_env(data, env)` <a id="method-c-for_env"></a> <a id="for_env-class_method"></a>
The defaults section merged with the environment's overrides

### `load(path)` <a id="method-c-load"></a> <a id="load-class_method"></a>
Apply the file at `path` once; later calls with the same path do nothing
- **`@param`** `path` [String]
- **`@return`** [void]

### `read(path)` <a id="method-c-read"></a> <a id="read-class_method"></a>
A YAML config file as a symbol-keyed hash (empty when the file is)
