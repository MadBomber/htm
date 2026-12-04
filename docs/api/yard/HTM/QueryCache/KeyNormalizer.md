# Module HTM::QueryCache::KeyNormalizer <a id="module-HTM-QueryCache-KeyNormalizer"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/query_cache.rb |

Turns cache key arguments into strings

Uses type-safe serialization to prevent cache poisoning via malicious to_s.
Only known safe types are serialized; unknown types include class name.

## Public Class Methods
### `normalize(arg)` <a id="method-c-normalize"></a> <a id="normalize-class_method"></a>
Normalize an argument for cache key generation
- **`@param`** `arg` [Object] Argument to normalize
- **`@return`** [String] Normalized string representation

### `normalize_pairs(hash)` <a id="method-c-normalize_pairs"></a> <a id="normalize_pairs-class_method"></a>
- **`@param`** `hash` [Hash] Hash argument
- **`@return`** [Array<String>] "key=>value" pairs, sorted by key for
deterministic ordering, with keys and values normalized

### `normalize_scalar(arg)` <a id="method-c-normalize_scalar"></a> <a id="normalize_scalar-class_method"></a>
- **`@param`** `arg` [Object] Argument that is not a Range, Array or Hash
- **`@return`** [String] Normalized string representation
