# Module HTM::LongTermMemory::HybridSearch::RrfRows <a id="module-HTM-LongTermMemory-HybridSearch-RrfRows"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/long_term_memory/hybrid_search.rb |

The rows hybrid search returns

## Constants
### `RANK_KEYS` <a id="constant-RANK_KEYS"></a> <a id="RANK_KEYS-constant"></a>
The rank column of each search, by the name it has in a row's sources

## Public Class Methods
### `normalize(row, tag_depth_map)` <a id="method-c-normalize"></a> <a id="normalize-class_method"></a>
Give an rrf_scores row string keys, parsed matched_tags, a tag_depth_score,
the sources that found it, Float scores, its entity_matches (how many of the
query's entities it mentions), and every rank key (nil for a source that did
not find it)
- **`@param`** `row` [Hash] rrf_scores row
- **`@param`** `tag_depth_map` [Hash] see TagDepth.map
- **`@return`** [Hash]

### `numbers(row)` <a id="method-c-numbers"></a> <a id="numbers-class_method"></a>
- **`@param`** `row` [Hash] rrf_scores row with string keys
- **`@return`** [Hash] its scores as Floats and its entity_matches as an Integer (0.0 and 0 when absent)

### `parse_pg_array(pg_array)` <a id="method-c-parse_pg_array"></a> <a id="parse_pg_array-class_method"></a>
Parse PostgreSQL array string to Ruby array
- **`@param`** `pg_array` [String, Array, Sequel::Postgres::PGArray, nil] PostgreSQL array or Ruby array
- **`@return`** [Array<String>] Parsed array

### `parse_pg_array_literal(text)` <a id="method-c-parse_pg_array_literal"></a> <a id="parse_pg_array_literal-class_method"></a>
- **`@param`** `text` [String] PostgreSQL array literal ({val1,val2,val3})
- **`@return`** [Array<String>] the values, unquoted; [text] for other text

### `sources(row)` <a id="method-c-sources"></a> <a id="sources-class_method"></a>
- **`@param`** `row` [Hash] rrf_scores row with string keys
- **`@return`** [Array<String>] 'vector', 'fulltext', 'tags' and 'entities',
for each search that ranked the row
