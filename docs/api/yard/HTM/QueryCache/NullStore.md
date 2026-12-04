# Class HTM::QueryCache::NullStore <a id="class-HTM-QueryCache-NullStore"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/query_cache.rb |

The entries of a disabled cache: nothing is stored or counted

## Public Instance Methods
### `clear()` <a id="method-i-clear"></a> <a id="clear-instance_method"></a>
- **`@return`** [void]

### `invalidate(_methods)` <a id="method-i-invalidate"></a> <a id="invalidate-instance_method"></a>
- **`@param`** `_methods` [Array<Symbol>] Method names
- **`@return`** [Integer] 0

### `stats()` <a id="method-i-stats"></a> <a id="stats-instance_method"></a>
- **`@return`** [nil]
