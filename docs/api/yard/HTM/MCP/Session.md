# Module HTM::MCP::Session <a id="module-HTM-MCP-Session"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/mcp/tools.rb |

Session state for the current robot Each MCP client spawns its own server
process, so this is naturally isolated

## Constants
### `DEFAULT_ROBOT_NAME` <a id="constant-DEFAULT_ROBOT_NAME"></a> <a id="DEFAULT_ROBOT_NAME-constant"></a>
Not documented.

## Attributes
### `logger` [R] <a id="attribute-c-logger"></a> <a id="logger-class_method"></a>
Returns the value of attribute logger.

## Public Class Methods
### `attach_logger(logger)` <a id="method-c-attach_logger"></a> <a id="attach_logger-class_method"></a>
Use the given logger for all MCP session logging

### `htm_instance()` <a id="method-c-htm_instance"></a> <a id="htm_instance-class_method"></a>
Not documented.

### `robot_initialized?()` <a id="method-c-robot_initialized-3F"></a> <a id="robot_initialized?-class_method"></a>
- **`@return`** [Boolean]

### `robot_name()` <a id="method-c-robot_name"></a> <a id="robot_name-class_method"></a>
Not documented.

### `set_robot(name)` <a id="method-c-set_robot"></a> <a id="set_robot-class_method"></a>
Not documented.
