# Class HTM::WorkingMemory::Store <a id="class-HTM-WorkingMemory-Store"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/working_memory/store.rb |

Unsynchronized node storage: entries by key plus their access order.
WorkingMemory wraps every call in its mutex.

## Public Instance Methods
### `clear()` <a id="method-i-clear"></a> <a id="clear-instance_method"></a>
Removes every entry
- **`@return`** [void]

### `delete(key)` <a id="method-i-delete"></a> <a id="delete-instance_method"></a>
Removes an entry
- **`@param`** `key` [Object] Node identifier
- **`@return`** [Entry, nil] The removed entry

### `evict(needed_tokens, now = Time.now)` <a id="method-i-evict"></a> <a id="evict-instance_method"></a>
Removes entries in eviction order until at least needed_tokens are freed
- **`@param`** `needed_tokens` [Integer] Tokens to free
- **`@param`** `now` [Time] Reference time for recency
- **`@return`** [Array<Hash>] Evicted nodes as { key:, value: }

### `initialize()` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@return`** [Store] a new instance of Store

### `key?(key)` <a id="method-i-key-3F"></a> <a id="key?-instance_method"></a>
- **`@param`** `key` [Object] Node identifier
- **`@return`** [Boolean]

### `ordered(strategy, now = Time.now)` <a id="method-i-ordered"></a> <a id="ordered-instance_method"></a>
Entries ordered for context assembly
- **`@param`** `strategy` [Symbol] :recent, :frequent or :balanced
- **`@param`** `now` [Time] Reference time for recency
- **`@raise`** [ArgumentError] for an unknown strategy
- **`@return`** [Array<Entry>]

### `ordered_pairs(strategy, now = Time.now)` <a id="method-i-ordered_pairs"></a> <a id="ordered_pairs-instance_method"></a>
Like #ordered, with each entry's key: [[key, entry], ...]

### `put(key, entry)` <a id="method-i-put"></a> <a id="put-instance_method"></a>
Stores an entry and marks it most recently accessed
- **`@param`** `key` [Object] Node identifier
- **`@param`** `entry` [Entry]
- **`@return`** [void]

### `size()` <a id="method-i-size"></a> <a id="size-instance_method"></a>
- **`@return`** [Integer] Number of entries

### `tokens()` <a id="method-i-tokens"></a> <a id="tokens-instance_method"></a>
- **`@return`** [Integer] Total tokens across all entries
