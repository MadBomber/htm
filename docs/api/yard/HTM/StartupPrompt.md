# Module HTM::StartupPrompt <a id="module-HTM-StartupPrompt"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/startup_prompt.rb |

The system prompt that tells a robot it has an HTM long-term memory and how to
use it: recall before saying it does not know, remember what is worth keeping,
and treat memories as dated evidence.

**@example A robot using the Ruby API**
```ruby
chat.with_instructions(HTM.startup_prompt(robot_name: htm.robot_name))
```

**@example A robot using the HTM MCP server**
```ruby
HTM::StartupPrompt.render(robot_name: "Assistant", channel: :mcp)
```

## Constants
### `BASE` <a id="constant-BASE"></a> <a id="BASE-constant"></a>
Guidance every robot gets

### `CHANNEL_GUIDANCE` <a id="constant-CHANNEL_GUIDANCE"></a> <a id="CHANNEL_GUIDANCE-constant"></a>
Guidance added for each way a robot reaches HTM

### `DEFAULT_ROBOT` <a id="constant-DEFAULT_ROBOT"></a> <a id="DEFAULT_ROBOT-constant"></a>
Name used when no robot name is given

### `MCP_TOOLS` <a id="constant-MCP_TOOLS"></a> <a id="MCP_TOOLS-constant"></a>
Extra guidance for a robot that reaches HTM through the MCP server

## Public Class Methods
### `render(robot_name: nil, user: ENV.fetch('USER', nil), channel: :api)` <a id="method-c-render"></a> <a id="render-class_method"></a>
- **`@param`** `robot_name` [String, nil] The robot's name
- **`@param`** `user` [String, nil] The person the robot works with; omitted when nil or empty
- **`@param`** `channel` [Symbol] How the robot reaches HTM: :api (Ruby) or :mcp
(adds guidance on the HTM MCP tools)
- **`@raise`** [KeyError] for an unknown channel
- **`@return`** [String] The prompt

### `user_line(user)` <a id="method-c-user_line"></a> <a id="user_line-class_method"></a>
- **`@param`** `user` [String, nil] The person the robot works with
- **`@return`** [String] A sentence naming the user, or "" without one
