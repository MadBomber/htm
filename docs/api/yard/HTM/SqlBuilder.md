# Class HTM::SqlBuilder <a id="class-HTM-SqlBuilder"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | SingleForwardable |
| **Defined in** | lib/htm/sql_builder.rb |

SQL building utilities for constructing safe, parameterized queries

Provides class methods for building SQL conditions for:
*   Timeframe filtering (single range or multiple ranges)
*   Metadata filtering (JSONB containment)
*   Embedding conversion to pgvector sparsevec literals (SQL injection
    prevention)
*   LIKE pattern sanitization (wildcard injection prevention)

All methods use proper escaping and parameterization to prevent SQL injection.

**@example Build a timeframe condition**
```ruby
HTM::SqlBuilder.timeframe_condition(1.week.ago..Time.now)
# => "(created_at BETWEEN '2024-01-01' AND '2024-01-08')"
```

**@example Build a metadata condition**
```ruby
HTM::SqlBuilder.metadata_condition({ priority: "high" })
# => "(metadata @> '{\"priority\":\"high\"}'::jsonb)"
```

**@example Sanitize an embedding**
```ruby
HTM::SqlBuilder.sanitize_embedding([0.1, 0.2, 0.3])
# => "{1:0.1,2:0.2,3:0.3}/2000"
```

**@example Sanitize a LIKE pattern**
```ruby
HTM::SqlBuilder.sanitize_like_pattern("test%pattern")
# => "test\\%pattern"
```

## Constants
### `MAX_EMBEDDING_DIMENSION` <a id="constant-MAX_EMBEDDING_DIMENSION"></a> <a id="MAX_EMBEDDING_DIMENSION-constant"></a>
Declared dimension of the nodes.embedding sparsevec column

### `MAX_SPARSE_NONZERO` <a id="constant-MAX_SPARSE_NONZERO"></a> <a id="MAX_SPARSE_NONZERO-constant"></a>
pgvector's HNSW index on sparsevec accepts at most this many non-zero elements

## Public Class Methods
### `and_filter_conditions()` <a id="method-c-and_filter_conditions"></a> <a id="and_filter_conditions-class_method"></a>
Filter conditions as an "AND ..." suffix for a WHERE clause
- **`@return`** [String] "" when there is nothing to filter

### `apply_metadata(scope, metadata, column: "metadata")` <a id="method-c-apply_metadata"></a> <a id="apply_metadata-class_method"></a>
Apply metadata filter to Sequel dataset
- **`@param`** `scope` [Sequel::Dataset] Base dataset
- **`@param`** `metadata` [Hash] Metadata to filter by
- **`@param`** `column` [String] Column name (default: "metadata")
- **`@return`** [Sequel::Dataset] Filtered dataset

### `apply_timeframe(scope, timeframe, column: :created_at)` <a id="method-c-apply_timeframe"></a> <a id="apply_timeframe-class_method"></a>
Apply timeframe filter to Sequel dataset
- **`@param`** `scope` [Sequel::Dataset] Base dataset
- **`@param`** `timeframe` [nil, Range, Array<Range>] Time range(s)
- **`@param`** `column` [Symbol] Column name (default: :created_at)
- **`@return`** [Sequel::Dataset] Filtered dataset

### `between_condition(column, range)` <a id="method-c-between_condition"></a> <a id="between_condition-class_method"></a>
- **`@param`** `column` [String] Column name
- **`@param`** `range` [Range<Time>] Time range
- **`@return`** [String] "(column BETWEEN 'begin' AND 'end')" with quoted ISO 8601 times

### `filter_conditions(timeframe, metadata, table_alias: nil)` <a id="method-c-filter_conditions"></a> <a id="filter_conditions-class_method"></a>
Timeframe and metadata filter conditions, for the searches to AND together
- **`@param`** `timeframe` [nil, Range, Array<Range>] Time range(s)
- **`@param`** `metadata` [Hash, nil] Metadata the node must contain
- **`@param`** `table_alias` [String, nil] Table alias (default: none)
- **`@return`** [Array<String>] zero, one or two SQL conditions

### `metadata_condition(metadata, table_alias: nil, column: "metadata")` <a id="method-c-metadata_condition"></a> <a id="metadata_condition-class_method"></a>
Build SQL condition for metadata filtering (JSONB containment)
- **`@param`** `metadata` [Hash] Metadata to filter by
- **`@param`** `table_alias` [String, nil] Table alias (default: none)
- **`@param`** `column` [String] Column name (default: "metadata")
- **`@return`** [String, nil] SQL condition or nil for no filter

### `sanitize_like_pattern(pattern)` <a id="method-c-sanitize_like_pattern"></a> <a id="sanitize_like_pattern-class_method"></a>
Sanitize a string for use in SQL LIKE patterns

Escapes SQL LIKE wildcards (% and _) to prevent pattern injection.
- **`@param`** `pattern` [String] Pattern to sanitize
- **`@return`** [String] Sanitized pattern safe for LIKE queries

### `timeframe_condition(timeframe, table_alias: nil, column: "created_at")` <a id="method-c-timeframe_condition"></a> <a id="timeframe_condition-class_method"></a>
Build SQL condition for timeframe filtering
- **`@param`** `timeframe` [nil, Range, Array<Range>] Time range(s)
- **`@param`** `table_alias` [String, nil] Table alias (default: none)
- **`@param`** `column` [String] Column name (default: "created_at")
- **`@return`** [String, nil] SQL condition or nil for no filter

### `vector_search_sql(filters = [])` <a id="method-c-vector_search_sql"></a> <a id="vector_search_sql-class_method"></a>
SQL for a nearest-neighbor query; binds the embedding twice, then the limit
- **`@param`** `filters` [Array<String>] extra conditions to AND into the WHERE clause
- **`@return`** [String]
