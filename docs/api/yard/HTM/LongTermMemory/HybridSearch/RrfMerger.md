# Class HTM::LongTermMemory::HybridSearch::RrfMerger <a id="class-HTM-LongTermMemory-HybridSearch-RrfMerger"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/long_term_memory/hybrid_search.rb |

Merges ranked result lists with Reciprocal Rank Fusion

## Constants
### `SOURCE_FIELDS` <a id="constant-SOURCE_FIELDS"></a> <a id="SOURCE_FIELDS-constant"></a>
The rank key and the result fields each source sets on an entry

## Public Instance Methods
### `add(source, results)` <a id="method-i-add"></a> <a id="add-instance_method"></a>
Add one source's results, best first
- **`@param`** `source` [String] 'vector', 'fulltext' or 'tags'
- **`@param`** `results` [Array<Hash>] Results with string keys
- **`@return`** [RrfMerger] self

### `initialize()` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@return`** [RrfMerger] a new instance of RrfMerger

### `results()` <a id="method-i-results"></a> <a id="results-instance_method"></a>
- **`@return`** [Array<Hash>] the merged entries, highest RRF score first
