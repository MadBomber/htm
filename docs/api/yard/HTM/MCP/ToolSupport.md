# Module HTM::MCP::ToolSupport <a id="module-HTM-MCP-ToolSupport"></a>

|  |  |
| --- | --- |
| **Includes** | [HTM::NodeView](../NodeView.md) |
| **Defined in** | lib/htm/mcp/tool_support.rb |

Private helpers shared by the MCP tool and resource classes: session access,
logging through the session logger and JSON responses; the node, recall and
statistics shapes come from HTM::NodeView.

## Constants
### `CONFIRMATION` <a id="constant-CONFIRMATION"></a> <a id="CONFIRMATION-constant"></a>
The value a caller passes as confirm: to allow a permanent delete

### `TOOL_ERRORS` <a id="constant-TOOL_ERRORS"></a> <a id="TOOL_ERRORS-constant"></a>
Errors a tool reports as a failure response instead of raising
