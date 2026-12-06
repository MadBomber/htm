# Module HTM::LongTermMemory::RelevanceScorer::TagSearch <a id="module-HTM-LongTermMemory-RelevanceScorer-TagSearch"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/long_term_memory/relevance_scorer.rb |

The dataset behind RelevanceScorer#search_by_tags

## Constants
### `COLUMNS` <a id="constant-COLUMNS"></a> <a id="COLUMNS-constant"></a>
Columns a tag search returns for each node

### `MATCHES` <a id="constant-MATCHES"></a> <a id="MATCHES-constant"></a>
How a match mode narrows the nodes under any of the wanted tags

## Public Class Methods
### `query(tags, match, filters)` <a id="method-c-query"></a> <a id="query-class_method"></a>
Distinct nodes under `tags` that pass `filters`

A node is under a tag when it carries that tag or one below it: "database"
finds a node tagged "database:postgresql".
- **`@param`** `tags` [Array<String>] Tag names
- **`@param`** `match` [Symbol] :any (under at least one of the tags) or :all (under every tag)
- **`@param`** `filters` [HTM::SearchFilters] timeframe, metadata, axis, as_of (SearchFilters.none for none)
- **`@raise`** [KeyError] For a match mode other than :any or :all
- **`@return`** [Sequel::Dataset]

### `rows(dataset)` <a id="method-c-rows"></a> <a id="rows-class_method"></a>
- **`@param`** `dataset` [Sequel::Dataset] Node rows selected by #query
- **`@return`** [Array<Hash>] the rows, with string keys

### `wanted_tags(names)` <a id="method-c-wanted_tags"></a> <a id="wanted_tags-class_method"></a>
- **`@param`** `names` [Array<String>] Tag names
- **`@return`** [Sequel::SQL::AliasedExpression] the names as the rows of wanted(name)
