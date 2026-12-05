# Class HTM::Admin::MemoryCommands::WorkingMemory <a id="class-HTM-Admin-MemoryCommands-WorkingMemory"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::Admin::MemoryCommands::Base](Base.md) |
| **Defined in** | lib/htm/admin/memory_commands/working_memory.rb |

Commands on a robot's working memory: list it, assemble it into an LLM
context, clear it. The memory is reloaded from the database, so it is the
context the robot built up in earlier runs.

**`@example`**
```ruby
HTM::Admin::MemoryCommands::WorkingMemory.new(robot: "coder").context(strategy: "recent")
```

## Constants
### `STRATEGIES` <a id="constant-STRATEGIES"></a> <a id="STRATEGIES-constant"></a>
Not documented.

## Public Instance Methods
### `clear()` <a id="method-i-clear"></a> <a id="clear-instance_method"></a>
Clear the robot's working memory; the memories stay in long-term memory
- **`@return`** [Hash] { robot_name:, cleared: }

### `context(strategy: 'balanced', max_tokens: nil)` <a id="method-i-context"></a> <a id="context-instance_method"></a>
The working memory as one context string for an LLM prompt; text output is the
context alone, ready to pipe
- **`@param`** `strategy` [String] recent, frequent or balanced
- **`@param`** `max_tokens` [Integer, nil] token budget (the working memory size when nil)
- **`@raise`** [ArgumentError] for an unknown strategy
- **`@return`** [Hash] { robot_name:, strategy:, node_count:, token_count:, context: }

### `list()` <a id="method-i-list"></a> <a id="list-instance_method"></a>
The robot's working memory entries, most recently remembered first
- **`@return`** [Hash] { robot_name:, count:, working_memory: }
