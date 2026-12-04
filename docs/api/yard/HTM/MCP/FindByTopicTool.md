# Class HTM::MCP::FindByTopicTool <a id="class-HTM-MCP-FindByTopicTool"></a>

|  |  |
| --- | --- |
| **Inherits** | FastMcp::Tool |
| **Includes** | [HTM::MCP::ToolSupport](ToolSupport.md) |
| **Defined in** | lib/htm/mcp/tools.rb |

Tool: Find nodes by topic with fuzzy option

## Public Instance Methods
### `call(topic:, fuzzy: nil, exact: nil, limit: 20, min_similarity: 0.3)` <a id="method-i-call"></a> <a id="call-instance_method"></a>
fuzzy and exact are optional flags; an omitted flag means false
