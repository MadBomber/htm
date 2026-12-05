# Class HTM::Admin::MemoryCommands::Base <a id="class-HTM-Admin-MemoryCommands-Base"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::Admin::Console](../Console.md) |
| **Defined in** | lib/htm/admin/memory_commands.rb |

The memory commands' shared terminal: the robot's HTM, JSON or text output,
and how a node or result is printed

## Public Instance Methods
### `initialize(robot: nil, json: nil, full: nil, memory: nil)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `robot` [String, nil] robot name (see MemoryCommands.robot_name)
- **`@param`** `json` [Boolean, nil] print JSON instead of text
- **`@param`** `full` [Boolean, nil] print whole contents instead of previews
- **`@param`** `memory` [HTM, nil] the memory to use (a test's); built from +robot+ when nil
- **`@return`** [Base] a new instance of Base
