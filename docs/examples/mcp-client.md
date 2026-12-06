# MCP Client Example

This example demonstrates using the HTM MCP (Model Context Protocol) server with an interactive AI chat interface.

**Source:** [`examples/09_mcp_client.rb`](https://github.com/madbomber/htm/blob/main/examples/09_mcp_client.rb)

## Overview

The MCP Client example shows:

- Connecting to the HTM MCP server via STDIO transport with RubyLLM's built-in MCP client (`RubyLLM::MCP`, part of ruby_llm 2.1+; no extra gem needed)
- Interactive chat with tool calling, using a local LM Studio model
- Memory operations through natural language
- Session persistence and restoration
- Available tools and resources

## Prerequisites

```bash
# Install LM Studio from https://lmstudio.ai (it ships the `lms` CLI), then:
lms server start                 # serves http://localhost:1234/v1
lms get openai/gpt-oss-20b       # or another model that supports tool calling

# Set up the examples database
asgard examples setup
```

## Running the Example

```bash
ruby examples/09_mcp_client.rb
```

## Code Walkthrough

### MCP Client Setup

Describe the server in a `RubyLLM::MCP` subclass. A `command` starts a local server that speaks MCP over stdio: here the repository's `bin/htm mcp`. The child process inherits only a short list of safe environment variables, so pass along the `HTM_*` settings (database, providers), Bundler's, and `RUBYOPT`.

```ruby
class HTMMemoryServer < RubyLLM::MCP
  command RbConfig.ruby, File.expand_path('../bin/htm', __dir__), 'mcp'
  env(**ENV.select { |key, _| key.start_with?('HTM_', 'BUNDLE') || key == 'RUBYOPT' }.transform_keys(&:to_sym))
  timeout 60 # seconds; embedding generation can be slow on a cold model
end

# Configure RubyLLM for LM Studio the same way HTM does
# (registers the :lms provider, sets lms_api_base from HTM.config.lms_url)
HTM.config.configure_ruby_llm(:lms)

# The server process starts on the first request
@mcp_client = HTMMemoryServer.new
@tools = @mcp_client.tools
```

### Set Robot Identity

HTM's tools have snake_case names (`set_robot`, `stats`, ...), so the example looks them up by name. Calling a tool returns a `RubyLLM::MCP::Result` whose `text` holds the tool's JSON.

```ruby
set_robot_tool = @tools.find { |t| t.name == 'set_robot' }
result = set_robot_tool.call(name: "My Assistant")
JSON.parse(result.text) # => {"success" => true, "robot_name" => "My Assistant", ...}
```

### Chat with Tools

```ruby
# LM Studio is a local provider: any model id is accepted and
# LM Studio just-in-time loads the model on the first request
@chat = RubyLLM.chat(model: 'openai/gpt-oss-20b', provider: :lms)

# Attach the MCP server's tools to the chat
@chat.with_mcp(@mcp_client)

# Log tool calls
@chat.before_tool_call do |tool_call|
  puts "\n[Tool Call] #{tool_call.name}"
  puts "  Arguments: #{tool_call.arguments.inspect}"
end
@chat.after_tool_result do |result|
  puts '[Tool Result]'
  puts "  Result: #{result.respond_to?(:text) ? result.text : result}"  # first 200 characters
end

# Natural language interactions
response = @chat.ask("Remember that the API rate limit is 1000 requests per minute")
# The LLM will call the remember tool automatically

response = @chat.ask("What do you know about databases?")
# The LLM will call the recall tool and summarize results
```

The client's banner suggests time-aware queries too: "Remember that we deployed v2 of billing last Tuesday", "What happened with billing last week?", "Where did Alice live a year ago?" (`as_of`) and "Show the timeline of node 42".

### Session Restoration

On startup the client asks for a robot name (or takes `HTM_ROBOT_NAME`; the default is `Assistant`), calls `set_robot`, and, if that robot's working memory holds anything, offers to restore it into the chat:

```ruby
get_wm_tool = @tools.find { |t| t.name == 'get_working_memory' }
response = JSON.parse(get_wm_tool.call.text)

if response['success'] && response['count'].to_i > 0
  # After the user answers y: restore previous memories to chat context
  memories = response['working_memory'].map do |mem|
    tags = mem['tags'].empty? ? '' : " [#{mem['tags'].join(', ')}]"
    "- #{mem['content']}#{tags}"
  end
  @chat.add_message(role: :user, content: "Previous session context: ...#{memories.join("\n")}...")
  @chat.add_message(role: :assistant,
                    content: "I've restored context from our previous session. How can I help you today?")
end
```

## Available Commands

| Command | Description |
|---------|-------------|
| `/tools` | List available MCP tools |
| `/resources` | List available MCP resources |
| `/stats` | Show memory statistics |
| `/tags` | List all tags |
| `/clear` | Clear chat history (a fresh chat with the tools attached) |
| `/help` | Show help |
| `/exit` | Quit (also `/quit`, `/q`) |

## Available MCP Tools

The server exposes 64 tools with snake_case names. The client uses these most; see the [MCP Server Guide](../guides/mcp-server.md#tools-reference) for the rest (node editing, tag analysis, entities, file loading, robot teams, groups).

| Tool | Description |
|------|-------------|
| `set_robot` | Set the current robot identity |
| `remember` | Store information in memory (optional `occurred_at`, `occurred_until`, `valid_from`, `valid_until`) |
| `recall` | Query memories by topic (optional `timeframe`, `time_axis`, `as_of`) |
| `forget` | Delete a memory by ID |
| `list_tags` | List all hierarchical tags |
| `stats` | Show memory statistics |
| `get_working_memory` | Get current working memory |
| `timeline` | States and transitions of a memory over time |

## Example Interactions

The reply is prefixed with the robot name (`Assistant` by default).

```
you> Remember that the PostgreSQL connection string is in the DATABASE_URL env var

[Tool Call] remember
  Arguments: {"content" => "PostgreSQL connection string is in DATABASE_URL env var"}
[Tool Result]
  Result: {"success": true, "node_id": 42}

Assistant> I've stored that information about the PostgreSQL connection string.

you> What do you know about databases?

[Tool Call] recall
  Arguments: {"query" => "databases", "limit" => 5}
[Tool Result]
  Result: {"memories": [...]}

Assistant> Based on my memories, I know that:
1. PostgreSQL connection string is stored in DATABASE_URL env var
2. PostgreSQL supports vector search via pgvector
...
```

## Configuration

```bash
# Use a different LM Studio model (must support tool calling)
export CHAT_MODEL="qwen/qwen3-4b"

# Use an LM Studio server on another host or port
export HTM_PROVIDERS__LMS__URL="http://192.168.1.100:1234/v1"

# Set robot name via environment
export HTM_ROBOT_NAME="My Custom Bot"
```

## See Also

- [MCP Server Guide](../guides/mcp-server.md)
- [HTM API Reference](../api/htm.md)
- [RubyLLM MCP documentation](https://rubyllm.com)
