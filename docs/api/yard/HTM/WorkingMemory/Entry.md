# Class HTM::WorkingMemory::Entry <a id="class-HTM-WorkingMemory-Entry"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/working_memory/entry.rb |

A node held in working memory.

origin records how the node arrived: :local (added by this robot), :recall
(pulled in from long-term memory) or :sync (another robot in the group added
it).

## Attributes
### `access_count` [R] <a id="attribute-i-access_count"></a> <a id="access_count-instance_method"></a>
Returns the value of attribute access_count
- **`@return`** [Object] the current value of access_count

### `added_at` [R] <a id="attribute-i-added_at"></a> <a id="added_at-instance_method"></a>
Returns the value of attribute added_at
- **`@return`** [Object] the current value of added_at

### `last_accessed` [R] <a id="attribute-i-last_accessed"></a> <a id="last_accessed-instance_method"></a>
Returns the value of attribute last_accessed
- **`@return`** [Object] the current value of last_accessed

### `origin` [R] <a id="attribute-i-origin"></a> <a id="origin-instance_method"></a>
Returns the value of attribute origin
- **`@return`** [Object] the current value of origin

### `token_count` [R] <a id="attribute-i-token_count"></a> <a id="token_count-instance_method"></a>
Returns the value of attribute token_count
- **`@return`** [Object] the current value of token_count

### `value` [R] <a id="attribute-i-value"></a> <a id="value-instance_method"></a>
Returns the value of attribute value
- **`@return`** [Object] the current value of value

## Public Class Methods
### `recalled(row)` <a id="method-c-recalled"></a> <a id="recalled-class_method"></a>
Builds an entry from a node row returned by a long-term memory search. Counts
may arrive as Strings (from the database or cache); a missing last_accessed
means "now".
- **`@param`** `row` [Hash] Node row with String keys
- **`@return`** [Entry]

## Public Instance Methods
### `age(now)` <a id="method-i-age"></a> <a id="age-instance_method"></a>
- **`@param`** `now` [Time] Reference time
- **`@return`** [Float] Seconds since the node was last accessed (or added)

### `balanced_rank(now)` <a id="method-i-balanced_rank"></a> <a id="balanced_rank-instance_method"></a>
Sort key for the :balanced context strategy (ascending sort)
- **`@param`** `now` [Time] Reference time
- **`@return`** [Float]

### `eviction_rank(now)` <a id="method-i-eviction_rank"></a> <a id="eviction_rank-instance_method"></a>
Sort key for eviction (ascending sort; evicted first comes first). Rarely and
long-ago accessed entries score lowest, so they go first.
- **`@param`** `now` [Time] Reference time
- **`@return`** [Float]

### `frequency()` <a id="method-i-frequency"></a> <a id="frequency-instance_method"></a>
- **`@return`** [Integer] Access count, treating nil as zero

### `recency(now)` <a id="method-i-recency"></a> <a id="recency-instance_method"></a>
- **`@param`** `now` [Time] Reference time
- **`@return`** [Float] 1.0 for a node accessed just now, decaying hourly toward 0
