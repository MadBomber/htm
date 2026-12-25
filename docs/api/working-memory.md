# WorkingMemory Class

Token-limited active context for immediate LLM use.

## Overview

`HTM::WorkingMemory` manages the active conversation context within strict token limits. When capacity is reached, nodes are evicted from working memory; they stay in long-term storage.

**Key Features:**

- Token-based capacity management
- Access-order (LRU) tracking
- Eviction ranked by access count and recency
- Multiple context assembly strategies
- Real-time utilization monitoring
- Every public method is guarded by a mutex (thread-safe)

## Class Definition

```ruby
class HTM::WorkingMemory
  attr_reader :max_tokens
end
```

## Initialization

### `new(max_tokens:)` {: #new }

Create a new working memory instance.

```ruby
HTM::WorkingMemory.new(max_tokens: 128_000)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `max_tokens` | Integer | *required* | Maximum tokens allowed in working memory |

#### Returns

- `HTM::WorkingMemory` instance

#### Examples

```ruby
# Standard working memory (128K tokens)
wm = HTM::WorkingMemory.new(max_tokens: 128_000)

# Large context window (256K tokens)
wm = HTM::WorkingMemory.new(max_tokens: 256_000)

# Small working memory (32K tokens)
wm = HTM::WorkingMemory.new(max_tokens: 32_000)
```

---

## Instance Attributes

### `max_tokens` {: #max_tokens }

Maximum token capacity for this working memory.

- **Type**: Integer
- **Read-only**: Yes

```ruby
wm.max_tokens  # => 128000
```

---

## Public Methods

### `add(key, value, token_count:, access_count: 0)` {: #add }

Add a node to working memory.

```ruby
add(key, value, token_count:, access_count: 0)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `key` | Object | *required* | Node identifier (HTM uses the Integer node id) |
| `value` | String | *required* | Node content |
| `token_count` | Integer | *required* | Number of tokens in this node |
| `access_count` | Integer | `0` | How often the node has been accessed (used by eviction and the `:frequent` strategy) |

#### Returns

- `void`

#### Examples

```ruby
wm.add("fact_001", "PostgreSQL is our database", token_count: 50)
wm.add("decision_001", "Use microservices architecture", token_count: 120, access_count: 3)
```

#### Notes

- Does **not** check capacity - use `has_space?` first
- Replaces the node if the key already exists
- The node's origin is `:local`

---

### `add_entry(key, entry)` {: #add_entry }

Store a prepared `HTM::WorkingMemory::Entry`. `HTM#recall` uses it for nodes
pulled in from long-term memory, built with `Entry.recalled(row)`, which gives
them the origin `:recall` and keeps their access count and last access time.

```ruby
entry = HTM::WorkingMemory::Entry.recalled(node_row)
wm.add_entry(node_row['id'], entry)
```

An entry's `origin` is `:local` (added by this robot), `:recall` (recalled from
long-term memory) or `:sync` (added by another robot in the group).

---

### `remove(key)` {: #remove }

Remove a node from working memory.

```ruby
remove(key)
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `key` | Object | Node identifier |

#### Returns

- `void`

#### Side Effects

- Removes node from internal hash
- Removes from access order tracking

#### Examples

```ruby
# Remove a node
wm.remove("temp_note_123")

# Removing a key that is not present is a no-op
wm.remove("old_key")
```

---

### `has_space?(token_count)` {: #has_space }

Check if there's space for a node.

```ruby
has_space?(token_count)
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `token_count` | Integer | Number of tokens needed |

#### Returns

- `Boolean` - `true` if space available, `false` otherwise

#### Examples

```ruby
# Check before adding
if wm.has_space?(500)
  wm.add("new_node", "content...", token_count: 500)
else
  puts "Working memory full, need to evict"
end

# Check capacity for large addition
large_content_tokens = 5000
if wm.has_space?(large_content_tokens)
  wm.add("large_node", large_content, token_count: large_content_tokens)
else
  # Evict to make space
  evicted = wm.evict_to_make_space(large_content_tokens)
  wm.add("large_node", large_content, token_count: large_content_tokens)
end
```

---

### `evict_to_make_space(needed_tokens)` {: #evict_to_make_space }

Evict nodes to free up space for new content.

```ruby
evict_to_make_space(needed_tokens)
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `needed_tokens` | Integer | Number of tokens needed |

#### Returns

- `Array<Hash>` - Evicted nodes

Each hash contains:

```ruby
{
  key: "node_key",
  value: "node content..."
}
```

#### Eviction Strategy

Each node is ranked by `-(log(1 + access_count) + recency)`, where `recency = 1.0 / (1 + hours_since_last_access)`, and nodes are taken in ascending rank order until their token counts add up to at least `needed_tokens`.

#### Side Effects

- Removes evicted nodes from working memory
- Updates access order tracking

#### Examples

```ruby
# Make space for 10,000 tokens
evicted = wm.evict_to_make_space(10_000)

puts "Evicted #{evicted.length} nodes:"
evicted.each do |node|
  puts "  - #{node[:key]}"
end

# Make space and record the eviction in long-term memory
evicted = wm.evict_to_make_space(needed_tokens)
evicted_keys = evicted.map { |n| n[:key] }
long_term_memory.mark_evicted(robot_id: robot_id, node_ids: evicted_keys)
```

#### Notes

- Evicts nodes until at least `needed_tokens` are freed (the last node taken may free more than needed)
- May evict more than one node
- Only removes nodes from working memory; the caller marks them evicted in the database (`HTM#remember` and `HTM#recall` do this for you)

---

### `assemble_context(strategy:, max_tokens:, profile:)` {: #assemble_context }

Assemble context string for LLM consumption.

```ruby
assemble_context(strategy:, max_tokens: @max_tokens, profile: nil)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `strategy` | Symbol | *required* | Assembly strategy (`:recent`, `:frequent`, `:balanced`) |
| `max_tokens` | Integer | this memory's `max_tokens` | Token budget for the assembled context |
| `profile` | String, Integer, `HTM::Models::Entity`, `HTM::Profile` | `nil` | An entity (name, alias, id or record) whose [profile](../guides/profiles.md) goes first. It is not part of working memory and is never evicted, but it counts against `max_tokens`. A profile too long for the budget is cut by whole entries, a warning is logged and no memories are added |

#### Assembly Strategies

**`:recent`** - Most recently accessed first

```ruby
# Ordered by access time (newest first)
# Good for: Conversational continuity
```

**`:frequent`** - Most frequently accessed first

```ruby
# Ordered by access count (highest first)
# Good for: Critical information prioritization
```

**`:balanced`** - Weighted by access frequency and recency

```ruby
# Formula: log(1 + access_count) × (1.0 / (1 + hours_since_last_access))
# Good for: General-purpose use (recommended)
```

#### Returns

- `String` - Assembled context with nodes separated by `"\n\n"`. Nodes are taken in strategy order and assembly stops at the first node that would exceed the token budget.

Each node read from the database is prefixed with how it is known and when, e.g. `[stated 2026-11-21]` or `[inferred from #88, 2026-11-22, confidence 0.60]`. A node retired since it entered working memory (superseded, merged, archived) also gets a note, e.g. `(superseded by #41 on 2026-03-03: moved)`.

#### Raises

- `ArgumentError` - unknown strategy
- `HTM::NotFoundError`, `HTM::EntityError` - a `profile:` that names no entity, or several

#### Examples

```ruby
# Balanced context (recommended)
context = wm.assemble_context(strategy: :balanced)

# Recent conversations only
context = wm.assemble_context(strategy: :recent)

# Most frequently accessed information
context = wm.assemble_context(strategy: :frequent)

# Limited tokens
context = wm.assemble_context(
  strategy: :balanced,
  max_tokens: 50_000
)

# Use in LLM prompt
prompt = <<~PROMPT
  Context:
  #{context}

  Question: #{user_question}
PROMPT
```

#### Balanced Strategy Details

The balanced strategy uses a decay function (highest score first):

```ruby
score = Math.log(1 + access_count) * (1.0 / (1 + hours_since_last_access))
```

Examples:

| Access count | Age | Score |
|--------------|-----|-------|
| 10 | 1 hour | 1.20 |
| 10 | 5 hours | 0.40 |
| 3 | 1 hour | 0.69 |
| 3 | 5 hours | 0.23 |

A node that was never accessed (`access_count` 0) scores 0.

---

### `token_count()` {: #token_count }

Get current total tokens in working memory.

```ruby
token_count()
```

#### Returns

- `Integer` - Total tokens across all nodes

#### Examples

```ruby
current = wm.token_count
puts "Using #{current} tokens"

# Check if near capacity
if wm.token_count > wm.max_tokens * 0.9
  puts "Warning: Working memory 90% full"
end

# Calculate available space
available = wm.max_tokens - wm.token_count
puts "#{available} tokens available"
```

---

### `utilization_percentage()` {: #utilization_percentage }

Get working memory utilization as a percentage.

```ruby
utilization_percentage()
```

#### Returns

- `Float` - Percentage of capacity used (0.0-100.0, rounded to 2 decimals)

#### Examples

```ruby
util = wm.utilization_percentage
puts "Working memory: #{util}% full"

# Capacity warnings
case util
when 0..50
  puts "Plenty of space"
when 51..80
  puts "Getting full"
when 81..95
  puts "Warning: High utilization"
else
  puts "Critical: Near capacity"
end

# Progress bar
bar_length = (util / 2).round
bar = "█" * bar_length + "░" * (50 - bar_length)
puts "[#{bar}] #{util}%"
```

---

### `node_count()` {: #node_count }

Get the number of nodes in working memory.

```ruby
node_count()
```

#### Returns

- `Integer` - Number of nodes currently stored

#### Examples

```ruby
count = wm.node_count
puts "#{count} nodes in working memory"

# Average tokens per node
if count > 0
  avg = wm.token_count / count
  puts "Average: #{avg} tokens per node"
end

# Density check
if wm.node_count > 100
  puts "Warning: Many small nodes, consider consolidation"
end
```

---

### `clear()` {: #clear }

Remove every node from working memory. Returns `void`. (`HTM#clear_working_memory` also marks the nodes as out of working memory in the database.)

---

### `restore(robot_id)` {: #restore }

Refill working memory from the database: the nodes `robot_nodes` marks as in `robot_id`'s working memory, least recently remembered first, while they fit the token budget. A new process (the MCP server, the command line) uses it to pick up the context a robot built earlier.

#### Returns

- `Integer` - number of nodes now in working memory

---

### Sync methods

`HTM::RobotGroup` keeps the working memories of a group's robots in step over PostgreSQL LISTEN/NOTIFY. These methods apply another robot's change without sending a notification:

| Method | Effect |
|--------|--------|
| `add_from_sync(id:, content:, token_count:, created_at:)` | Adds the node under its Integer id with origin `:sync`, unless it is already present |
| `remove_from_sync(node_id)` | Removes the node |
| `clear_from_sync` | Removes every node |

---

## Usage Patterns

### Capacity Management

```ruby
# Check capacity before operations
def add_with_eviction(wm, ltm, robot_id, key, value, token_count)
  unless wm.has_space?(token_count)
    # Evict and mark in long-term memory
    evicted = wm.evict_to_make_space(token_count)
    evicted_keys = evicted.map { |n| n[:key] }
    ltm.mark_evicted(robot_id: robot_id, node_ids: evicted_keys) unless evicted_keys.empty?
  end

  wm.add(key, value, token_count: token_count)
end
```

### Monitoring

```ruby
# Working memory dashboard
def print_wm_status(wm)
  puts "Working Memory Status:"
  puts "  Nodes: #{wm.node_count}"
  puts "  Tokens: #{wm.token_count} / #{wm.max_tokens}"
  puts "  Utilization: #{wm.utilization_percentage}%"

  available = wm.max_tokens - wm.token_count
  puts "  Available: #{available} tokens"
end
```

### Strategic Context Assembly

```ruby
# Different contexts for different tasks
class ContextManager
  def initialize(wm)
    @wm = wm
  end

  def for_conversation
    # Recent context for chat continuity
    @wm.assemble_context(strategy: :recent, max_tokens: 8000)
  end

  def for_analysis
    # Frequently accessed context for deep analysis
    @wm.assemble_context(strategy: :frequent, max_tokens: 32000)
  end

  def for_general_task
    # Balanced for most tasks
    @wm.assemble_context(strategy: :balanced)
  end
end
```

### Access-Count Seeding

```ruby
# A node recalled from long-term memory keeps its access count,
# which feeds the :frequent and :balanced strategies
wm.add(42, "SQL injection vulnerability found in user input",
  token_count: 150,
  access_count: 12
)
```

## Performance Characteristics

### Time Complexity

| Operation | Complexity | Notes |
|-----------|------------|-------|
| `add` | O(n) | Hash insertion; the key is moved to the end of the access order |
| `remove` | O(n) | Array deletion requires scan |
| `has_space?` | O(n) | Sums all token counts |
| `evict_to_make_space` | O(n log n) | Sorting nodes |
| `assemble_context` | O(n log n) | Sorting + concatenation |
| `token_count` | O(n) | Sums all nodes |
| `node_count` | O(1) | Hash size |

### Space Complexity

- O(n) where n is the number of nodes
- Each node stores an `Entry`: value, token_count, access_count, last_accessed, added_at and origin

### Optimization Tips

1. **Batch Operations**: Add multiple nodes before checking space
2. **Token Limits**: Set `max_tokens` based on your LLM's context window
3. **Strategy Selection**: Use `:recent` for speed, `:balanced` for quality

## Internal Data Structures

### Node Storage

Nodes are `HTM::WorkingMemory::Entry` values held by `HTM::WorkingMemory::Store`, keyed by node id:

```ruby
HTM::WorkingMemory::Entry.new(
  value: "content...",
  token_count: 150,
  access_count: 2,
  last_accessed: Time.now,
  added_at: Time.now,
  origin: :local   # or :recall, :sync
)
```

### Access Order

`Store` also keeps the keys in the order they were stored, most recent at the end; `:recent` reads it newest first.

## Best Practices

### 1. Check Space Before Adding

```ruby
# Good
if wm.has_space?(tokens)
  wm.add(key, value, token_count: tokens)
else
  wm.evict_to_make_space(tokens)
  wm.add(key, value, token_count: tokens)
end

# Bad - may exceed capacity
wm.add(key, value, token_count: tokens)
```

### 2. Monitor Utilization

```ruby
# Set up alerts
if wm.utilization_percentage > 90
  warn "Working memory critically full"
end
```

### 3. Choose Right Strategy

```ruby
# For chat/conversation
context = wm.assemble_context(strategy: :recent)

# For analysis/reasoning
context = wm.assemble_context(strategy: :frequent)

# For general use
context = wm.assemble_context(strategy: :balanced)
```

## See Also

- [HTM API](htm.md) - Main class that uses WorkingMemory
- [LongTermMemory API](long-term-memory.md) - Persistent storage for evicted nodes
- [EmbeddingService API](embedding-service.md) - Token counting
