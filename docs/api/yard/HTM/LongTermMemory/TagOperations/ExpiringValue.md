# Class HTM::LongTermMemory::TagOperations::ExpiringValue <a id="class-HTM-LongTermMemory-TagOperations-ExpiringValue"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/long_term_memory/tag_operations.rb |

A value computed at most once per TTL, shared across threads

## Public Instance Methods
### `clear()` <a id="method-i-clear"></a> <a id="clear-instance_method"></a>
Forget the value, so the next fetch computes it
- **`@return`** [void]

### `fetch(now = Time.now)` <a id="method-i-fetch"></a> <a id="fetch-instance_method"></a>
The value, recomputed by the block when it has never been computed or has
expired
- **`@param`** `now` [Time] Current time
- **`@return`** [Object]
- **`@yield`** Computes a fresh value

### `initialize(ttl)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `ttl` [Numeric] Seconds the value stays fresh
- **`@return`** [ExpiringValue] a new instance of ExpiringValue
