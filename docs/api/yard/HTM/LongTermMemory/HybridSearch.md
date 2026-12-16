# Module HTM::LongTermMemory::HybridSearch <a id="module-HTM-LongTermMemory-HybridSearch"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/long_term_memory/hybrid_search.rb |

Hybrid search using Reciprocal Rank Fusion (RRF)

Performs up to four independent searches over the whole corpus and merges the
results:
1.  Vector similarity search for semantic matching (nearest neighbours of the
    query embedding)
2.  Full-text search for keyword matching
3.  Tag-based search for hierarchical category matching
4.  Entity search: when the query names entities memory knows (by name or
    alias, see HTM::EntityLookup.named_in), the nodes mentioning them. Nodes
    are ranked by the summed rarity weight of the named entities they mention
    (EntityRarity), so an entity few nodes mention counts for more than one
    most nodes mention; with entity.rarity_weighting off, by how many of them
    they mention. Nodes of equal weight (or count) share a rank, so each gets
    the same boost.

No search filters another: a node that is semantically close to the query but
shares no keyword or tag with it is still found.

Results are merged using RRF scoring. Nodes appearing in multiple searches
receive boosted scores, making them rank higher.

Tag scoring uses hierarchical depth matching - the more levels of a tag
hierarchy that match, the higher the score contribution.

RRF Formula: score = Σ 1/(k + rank) for each search where node appears. Nodes
with the same score (common among nodes only the entity search found, which
share a rank) come newest first, by id, so the order is the same on every run.

Results are cached for performance.

Security: All queries use parameterized placeholders to prevent SQL injection.

## Constants
### `CANDIDATE_MULTIPLIER` <a id="constant-CANDIDATE_MULTIPLIER"></a> <a id="CANDIDATE_MULTIPLIER-constant"></a>
Multiplier for candidates from each search We fetch more candidates than
requested to ensure good fusion

### `MAX_HYBRID_LIMIT` <a id="constant-MAX_HYBRID_LIMIT"></a> <a id="MAX_HYBRID_LIMIT-constant"></a>
Maximum results to prevent DoS via unbounded queries

### `RRF_K` <a id="constant-RRF_K"></a> <a id="RRF_K-constant"></a>
RRF constant - higher values reduce the impact of rank differences 60 is the
standard value from the original RRF paper

## Public Instance Methods
### `search_hybrid(query:, limit:, embedding_service:, candidate_limit: 100, filters: HTM::SearchFilters.none, explain: nil)` <a id="method-i-search_hybrid"></a> <a id="search_hybrid-instance_method"></a>
Hybrid search using Reciprocal Rank Fusion
- **`@param`** `query` [String] Search query
- **`@param`** `limit` [Integer] Maximum results (capped at MAX_HYBRID_LIMIT)
- **`@param`** `embedding_service` [Object] Service to generate embeddings
- **`@param`** `candidate_limit` [Integer] Base candidates per search; each search
(fulltext, tags, vector) takes candidate_limit * CANDIDATE_MULTIPLIER
- **`@param`** `filters` [HTM::SearchFilters] timeframe, metadata, time axis and as_of
- **`@param`** `explain` [Boolean, nil] true adds 'explain' to each node: its rank and raw score
in each search that found it, and its RRF score (see SearchExplanation)
- **`@return`** [Array<Hash>] Matching nodes; each is recorded as accessed, cached result or not
