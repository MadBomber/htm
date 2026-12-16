# Class HTM::WorkingMemory <a id="class-HTM-WorkingMemory"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/working_memory.rb, lib/htm/working_memory/entry.rb, lib/htm/working_memory/store.rb |

Working Memory - Token-limited active context for immediate LLM use

WorkingMemory manages the active conversation context within token limits.
When full, it evicts less important or older nodes back to long-term storage.

Thread Safety: All public methods are protected by a mutex to ensure safe
concurrent access from multiple threads. The node bookkeeping itself lives in
{Store}, which is not thread-safe on its own.

## Constants
### `SECONDS_PER_HOUR` <a id="constant-SECONDS_PER_HOUR"></a> <a id="SECONDS_PER_HOUR-constant"></a>
Seconds in an hour; recency decays on an hourly scale

## Attributes
### `max_tokens` [R] <a id="attribute-i-max_tokens"></a> <a id="max_tokens-instance_method"></a>
Returns the value of attribute max_tokens.

## Public Class Methods
### `context_prefixes(keys)` <a id="method-c-context_prefixes"></a> <a id="context_prefixes-class_method"></a>
The notes assemble_context puts before each node's text
- **`@param`** `keys` [Array] working-memory keys (node ids)
- **`@return`** [Array<Hash>] knowledge_labels and retirement_notes for +keys+

### `count_to_reach(counts, target)` <a id="method-c-count_to_reach"></a> <a id="count_to_reach-class_method"></a>
How many leading token counts it takes to reach a target. Counts are taken
until their sum is at least the target.
- **`@param`** `counts` [Array<Integer>] Token counts, in eviction order
- **`@param`** `target` [Integer] Tokens needed
- **`@return`** [Integer] Number of leading counts to take

### `fit_to_budget(entries, budget)` <a id="method-c-fit_to_budget"></a> <a id="fit_to_budget-class_method"></a>
Values of entries, in order, that fit within a token budget. Stops at the
first entry that would exceed it.
- **`@param`** `entries` [Array<Entry>] Ordered entries
- **`@param`** `budget` [Integer] Maximum total tokens
- **`@return`** [Array<String>] Entry values

### `knowledge_labels(keys)` <a id="method-c-knowledge_labels"></a> <a id="knowledge_labels-class_method"></a>
Epistemic labels for the nodes among `keys` (node ids); empty when there are
none or the database cannot be read
- **`@param`** `keys` [Array] working memory keys
- **`@return`** [Hash{Integer => String}]

### `restorable_entries(robot_id)` <a id="method-c-restorable_entries"></a> <a id="restorable_entries-class_method"></a>
The nodes a robot's working memory held, as add_from_sync arguments, least
recently remembered first
- **`@param`** `robot_id` [Integer]
- **`@return`** [Array<Hash>] { id:, content:, token_count:, created_at: }

### `retirement_notes(keys)` <a id="method-c-retirement_notes"></a> <a id="retirement_notes-class_method"></a>
Timeline notes for the retired nodes among `keys` (node ids); empty when there
are none or the database cannot be read
- **`@param`** `keys` [Array] working memory keys
- **`@return`** [Hash{Integer => String}]

### `with_prefixes(pairs)` <a id="method-c-with_prefixes"></a> <a id="with_prefixes-class_method"></a>
Each entry with the notes of context_prefixes put before its value
- **`@param`** `pairs` [Array<Array>] [key, entry] in context order
- **`@return`** [Array] the entries

## Public Instance Methods
### `add(key, value, token_count:, access_count: 0)` <a id="method-i-add"></a> <a id="add-instance_method"></a>
Add a node to working memory
- **`@param`** `key` [String] Node identifier
- **`@param`** `value` [String] Node content
- **`@param`** `token_count` [Integer] Number of tokens in this node
- **`@param`** `access_count` [Integer] Access count from long-term memory (default: 0)
- **`@return`** [void]

### `add_entry(key, entry)` <a id="method-i-add_entry"></a> <a id="add_entry-instance_method"></a>
Add a prepared entry, such as one recalled from long-term memory (see
{Entry.recalled})
- **`@param`** `key` [Object] Node identifier
- **`@param`** `entry` [Entry] The node
- **`@return`** [void]

### `add_from_sync(id:, content:, token_count:, created_at:)` <a id="method-i-add_from_sync"></a> <a id="add_from_sync-instance_method"></a>
Add a node from sync notification (bypasses normal add flow)

Called by RobotGroup when another robot adds to working memory. Does not
trigger notifications to avoid infinite loops.
- **`@param`** `id` [Integer] Node database ID
- **`@param`** `content` [String] Node content
- **`@param`** `token_count` [Integer] Token count
- **`@param`** `created_at` [Time] When node was created
- **`@return`** [void]

### `assemble_context(strategy:, max_tokens: @max_tokens, profile: nil)` <a id="method-i-assemble_context"></a> <a id="assemble_context-instance_method"></a>
Assemble context string for LLM
- **`@param`** `strategy` [Symbol] Assembly strategy (:recent, :frequent, :balanced)
- :recent - Most recently accessed (LRU)
- :frequent - Most frequently accessed (LFU)
- :balanced - Combines frequency × recency
- **`@param`** `max_tokens` [Integer] Optional token limit (default: this memory's limit)
- **`@param`** `profile` [HTM::Profile, HTM::Models::Entity, Integer, String, nil] An entity
(record, id, name or alias) or its profile. The profile goes first, ahead
of every memory (see HTM::Profile#to_context). It is not a node of
working memory, so eviction never touches it, and its tokens are taken
from max_tokens before the memories are fitted. A profile too long for
max_tokens is cut to the whole entries that fit, in context order
(identity, instruction, relationship, attribute), a warning is logged,
and no memory is added: the profile outranks every memory, so a memory
never takes room an entry of the profile could not get. max_tokens is
never exceeded. A profile with no active entry adds nothing. Without
profile: the context is the memories alone, exactly as before.
- **`@raise`** [HTM::NotFoundError, HTM::EntityError] for a profile: naming no
entity, or several
- **`@return`** [String] Assembled context. Each node is prefixed with how it
is known and when, e.g. "[stated 2026-11-21]" or
"[inferred from #88, 2026-11-22, confidence 0.60]" (see
HTM::Epistemics.labels). A node retired since it entered working
memory (superseded, merged, archived) also gets a note saying so,
e.g. "(superseded by #41 on 2026-03-03: moved)".

### `clear()` <a id="method-i-clear"></a> <a id="clear-instance_method"></a>
Clear all nodes from working memory
- **`@return`** [void]

### `clear_from_sync()` <a id="method-i-clear_from_sync"></a> <a id="clear_from_sync-instance_method"></a>
Clear all nodes from sync notification

Called by RobotGroup when another robot clears working memory.
- **`@return`** [void]

### `evict_to_make_space(needed_tokens)` <a id="method-i-evict_to_make_space"></a> <a id="evict_to_make_space-instance_method"></a>
Evict nodes to make space

Uses LFU + LRU strategy: Least Frequently Used + Least Recently Used,
combining access count and time since last access into one score.
- **`@param`** `needed_tokens` [Integer] Number of tokens needed
- **`@return`** [Array<Hash>] Evicted nodes

### `has_space?(token_count)` <a id="method-i-has_space-3F"></a> <a id="has_space?-instance_method"></a>
Check if there's space for a node
- **`@param`** `token_count` [Integer] Number of tokens needed
- **`@return`** [Boolean] true if space available

### `initialize(max_tokens:)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
Initialize working memory
- **`@param`** `max_tokens` [Integer] Maximum tokens allowed in working memory
- **`@return`** [WorkingMemory] a new instance of WorkingMemory

### `node_count()` <a id="method-i-node_count"></a> <a id="node_count-instance_method"></a>
Get node count
- **`@return`** [Integer] Number of nodes in working memory

### `remove(key)` <a id="method-i-remove"></a> <a id="remove-instance_method"></a>
Remove a node from working memory
- **`@param`** `key` [String] Node identifier
- **`@return`** [void]

### `remove_from_sync(node_id)` <a id="method-i-remove_from_sync"></a> <a id="remove_from_sync-instance_method"></a>
Remove a node from sync notification

Called by RobotGroup when another robot evicts from working memory.
- **`@param`** `node_id` [Integer] Node database ID
- **`@return`** [void]

### `restore(robot_id)` <a id="method-i-restore"></a> <a id="restore-instance_method"></a>
Refill from the database: the nodes it marks as in `robot_id`'s working
memory, oldest first, while they fit the token budget. A new process (the MCP
server, the command line) calls this to pick up the context a robot built up
earlier.
- **`@param`** `robot_id` [Integer]
- **`@return`** [Integer] nodes now in working memory

### `token_count()` <a id="method-i-token_count"></a> <a id="token_count-instance_method"></a>
Get current token count
- **`@return`** [Integer] Total tokens in working memory

### `under_profile(profile, strategy:, max_tokens:)` <a id="method-i-under_profile"></a> <a id="under_profile-instance_method"></a>
The context with a profile at its head: the profile's block, then the memories
that fit what is left of the budget. A profile cut to fit the budget is the
whole context.
- **`@param`** `profile` [HTM::Profile, HTM::Models::Entity, Integer, String] see #assemble_context
- **`@param`** `strategy` [Symbol]
- **`@param`** `max_tokens` [Integer]
- **`@return`** [String]

### `utilization_percentage()` <a id="method-i-utilization_percentage"></a> <a id="utilization_percentage-instance_method"></a>
Get utilization percentage
- **`@return`** [Float] Percentage of working memory used
