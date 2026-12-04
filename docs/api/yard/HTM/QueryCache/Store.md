# Class HTM::QueryCache::Store <a id="class-HTM-QueryCache-Store"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/query_cache.rb |

The entries of an enabled cache: a TTL LRU cache, the keys each method cached
(for selective invalidation), and hit/miss counts

## Constants
### `OPERATIONS` <a id="constant-OPERATIONS"></a> <a id="OPERATIONS-constant"></a>
Telemetry operation name for each outcome

## Public Instance Methods
### `clear()` <a id="method-i-clear"></a> <a id="clear-instance_method"></a>
- **`@return`** [void]

### `fetch(method, key)` <a id="method-i-fetch"></a> <a id="fetch-instance_method"></a>
The value cached under `key`, else the block's value, cached under `key` and
tracked under `method`
- **`@param`** `method` [Symbol] Method the key belongs to
- **`@param`** `key` [String] Cache key
- **`@return`** [Object]
- **`@yield`** Computes the value on a miss

### `initialize(size, ttl)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `size` [Integer] Maximum number of entries
- **`@param`** `ttl` [Integer] Time-to-live in seconds
- **`@return`** [Store] a new instance of Store

### `invalidate(methods)` <a id="method-i-invalidate"></a> <a id="invalidate-instance_method"></a>
Drop the entries cached by `methods`
- **`@param`** `methods` [Array<Symbol>] Method names
- **`@return`** [Integer] Number of keys dropped

### `record(outcome)` <a id="method-i-record"></a> <a id="record-instance_method"></a>
Count a hit or a miss, here and in telemetry
- **`@param`** `outcome` [Symbol] :hits or :misses
- **`@return`** [void]

### `stats()` <a id="method-i-stats"></a> <a id="stats-instance_method"></a>
- **`@return`** [Hash] hits:, misses:, hit_rate: (percent), size:
