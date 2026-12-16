# Module HTM::LongTermMemory::VectorSearch <a id="module-HTM-LongTermMemory-VectorSearch"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/long_term_memory/vector_search.rb |

Vector similarity search using pgvector

Performs semantic search by:
1.  Generating query embedding client-side
2.  Using pgvector cosine distance for similarity ranking
3.  Supporting timeframe (event or recorded axis), as_of and metadata
    filtering

Results are cached for performance.

Security: All queries use parameterized placeholders to prevent SQL injection.

## Constants
### `MAX_VECTOR_LIMIT` <a id="constant-MAX_VECTOR_LIMIT"></a> <a id="MAX_VECTOR_LIMIT-constant"></a>
Maximum results to prevent DoS via unbounded queries

## Public Instance Methods
### `search(query:, limit:, embedding_service:, filters: HTM::SearchFilters.none, explain: nil)` <a id="method-i-search"></a> <a id="search-instance_method"></a>
Vector similarity search
- **`@param`** `query` [String] Search query
- **`@param`** `limit` [Integer] Maximum results (capped at MAX_VECTOR_LIMIT)
- **`@param`** `embedding_service` [Object] Service to generate embeddings
- **`@param`** `filters` [HTM::SearchFilters] timeframe, metadata, time axis and as_of
- **`@param`** `explain` [Boolean, nil] true adds 'explain' to each node: its rank and
similarity in this search (see SearchExplanation)
- **`@return`** [Array<Hash>] Matching nodes; each is recorded as accessed, cached result or not
