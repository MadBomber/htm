# Class HTM::MCP::Tool <a id="class-HTM-MCP-Tool"></a>

|  |  |
| --- | --- |
| **Inherits** | FastMcp::Tool |
| **Includes** | [HTM::MCP::ToolSupport](ToolSupport.md) |
| **Defined in** | lib/htm/mcp/tool.rb |

Base class for HTM's MCP tools.

FastMcp names a tool after its class (HTM::MCP::SetRobotTool becomes
HTMMCPSetRobotTool); HTM's tools are named in snake_case without the Tool
suffix instead (set_robot, recall, group_remember, ...).

## Public Class Methods
### `destructive!()` <a id="method-c-destructive-21"></a> <a id="destructive!-class_method"></a>
Marks the tool as one that can remove data

### `inherited(tool)` <a id="method-c-inherited"></a> <a id="inherited-class_method"></a>
Names each tool after its class; a tool can still call tool_name with a name
of its own in its body

### `read_only!()` <a id="method-c-read_only-21"></a> <a id="read_only!-class_method"></a>
Marks the tool as only reading memory
