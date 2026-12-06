# Class HTM::LongTermMemory::HybridSearch::RrfSql::Source <a id="class-HTM-LongTermMemory-HybridSearch-RrfSql-Source"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/long_term_memory/hybrid_search.rb |

One ranked search in the RRF query

## Attributes
### `from` [R] <a id="attribute-i-from"></a> <a id="from-instance_method"></a>
Candidates CTE the ranking reads

### `name` [R] <a id="attribute-i-name"></a> <a id="name-instance_method"></a>
Table alias in rrf_scores

### `order` [R] <a id="attribute-i-order"></a> <a id="order-instance_method"></a>
Column ranked on, highest first

### `ranked_column` [R] <a id="attribute-i-ranked_column"></a> <a id="ranked_column-instance_method"></a>
Column the ranked CTE carries along

### `ranking` [R] <a id="attribute-i-ranking"></a> <a id="ranking-instance_method"></a>
Window function giving the rank: ROW_NUMBER() for a score that orders every
row, DENSE_RANK() for one with many ties

### `score_fields` [R] <a id="attribute-i-score_fields"></a> <a id="score_fields-instance_method"></a>
Its fields in rrf_scores

### `select_fields` [R] <a id="attribute-i-select_fields"></a> <a id="select_fields-instance_method"></a>
Its fields in the final SELECT

### `table` [R] <a id="attribute-i-table"></a> <a id="table-instance_method"></a>
Ranked CTE

## Public Instance Methods
### `from_entry(joined_id)` <a id="method-i-from_entry"></a> <a id="from_entry-instance_method"></a>
- **`@param`** `joined_id` [String, nil] the id of the sources before this one;
nil for the first source
- **`@return`** [String] the source's part of the FROM clause of rrf_scores

### `id()` <a id="method-i-id"></a> <a id="id-instance_method"></a>
- **`@return`** [String] the source's id column in rrf_scores

### `rank_term()` <a id="method-i-rank_term"></a> <a id="rank_term-instance_method"></a>
- **`@return`** [String] the source's RRF term: 1/(k + rank), 0 when it did not rank the node

### `ranked_cte()` <a id="method-i-ranked_cte"></a> <a id="ranked_cte-instance_method"></a>
- **`@return`** [String] the ranked CTE
