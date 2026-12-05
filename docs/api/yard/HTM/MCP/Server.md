# Module HTM::MCP::Server <a id="module-HTM-MCP-Server"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/mcp/server.rb |

MCP Server setup and lifecycle management

## Public Class Methods
### `check_database_config!()` <a id="method-c-check_database_config-21"></a> <a id="check_database_config!-class_method"></a>
Exit with how to configure the database when none is configured (env, --config
file, ~/.config/htm/htm.yml or defaults)

### `configure_htm!()` <a id="method-c-configure_htm-21"></a> <a id="configure_htm!-class_method"></a>
Not documented.

### `configure_logging!()` <a id="method-c-configure_logging-21"></a> <a id="configure_logging!-class_method"></a>
Not documented.

### `create_server()` <a id="method-c-create_server"></a> <a id="create_server-class_method"></a>
Not documented.

### `register_resources(server)` <a id="method-c-register_resources"></a> <a id="register_resources-class_method"></a>
Not documented.

### `register_tools(server)` <a id="method-c-register_tools"></a> <a id="register_tools-class_method"></a>
Not documented.

### `start()` <a id="method-c-start"></a> <a id="start-class_method"></a>
Not documented.

### `startup_error(*lines)` <a id="method-c-startup_error"></a> <a id="startup_error-class_method"></a>
Print `lines` to stderr, then exit 1. Not warn: it is silent once HTM sets
$VERBOSE to nil, and stdout belongs to the MCP protocol

### `verify_database_connection!()` <a id="method-c-verify_database_connection-21"></a> <a id="verify_database_connection!-class_method"></a>
Not documented.
