# Class HTM::LongTermMemory::HybridSearch::RrfSql::Query <a id="class-HTM-LongTermMemory-HybridSearch-RrfSql-Query"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/long_term_memory/hybrid_search.rb |

The query, including or leaving out CTEs by the components available:
*   Always: fulltext (tsvector + trigram) candidates
*   With tag_literals: tag candidates
*   With embedding_literal: vector candidates (nearest neighbours)
*   With entity_values: entity candidates (nodes mentioning the entities the
    query names)

## Attributes
### `additional_sql` [R] <a id="attribute-i-additional_sql"></a> <a id="additional_sql-instance_method"></a>
Extra WHERE conditions (no table alias)

### `additional_sql_n` [R] <a id="attribute-i-additional_sql_n"></a> <a id="additional_sql_n-instance_method"></a>
Extra WHERE conditions (with 'n.' alias)

### `candidate_limit` [R] <a id="attribute-i-candidate_limit"></a> <a id="candidate_limit-instance_method"></a>
Max candidates per source

### `disabled_sources` [R] <a id="attribute-i-disabled_sources"></a> <a id="disabled_sources-instance_method"></a>
Names (keys of SOURCES) of the sources left out whatever the query has
(search.disabled_sources); none when not given

### `embedding_literal` [R] <a id="attribute-i-embedding_literal"></a> <a id="embedding_literal-instance_method"></a>
SQL-escaped embedding vector (nil to skip vector)

### `entity_values` [R] <a id="attribute-i-entity_values"></a> <a id="entity_values-instance_method"></a>
"(entity id, named entity id), ..." rows mapping each member of a named
entity's family to that entity (nil to skip entities)

### `limit` [R] <a id="attribute-i-limit"></a> <a id="limit-instance_method"></a>
Final result limit

### `query_literal` [R] <a id="attribute-i-query_literal"></a> <a id="query_literal-instance_method"></a>
SQL-escaped query string

### `tag_literals` [R] <a id="attribute-i-tag_literals"></a> <a id="tag_literals-instance_method"></a>
Comma-separated SQL-escaped tag names (nil to skip tags)

## Public Instance Methods
### `ctes()` <a id="method-i-ctes"></a> <a id="ctes-instance_method"></a>
- **`@return`** [Array<String>] the CTEs, in the order the query needs them

### `embedding?()` <a id="method-i-embedding-3F"></a> <a id="embedding?-instance_method"></a>
- **`@return`** [Boolean] true when vector similarity takes part

### `enabled?(name)` <a id="method-i-enabled-3F"></a> <a id="enabled?-instance_method"></a>
- **`@param`** `name` [Symbol] a key of SOURCES
- **`@return`** [Boolean] false for a source in disabled_sources

### `entities?()` <a id="method-i-entities-3F"></a> <a id="entities?-instance_method"></a>
- **`@return`** [Boolean] true when entity candidates take part

### `entity_candidates_cte()` <a id="method-i-entity_candidates_cte"></a> <a id="entity_candidates_cte-instance_method"></a>
The nodes mentioning the entities the query names, those mentioning the most
of them first. A mention counts for the named entity its entity belongs to
(the family), so merged names count once. With rarity_weighting the nodes are
ordered by the summed weight of those entities instead (see EntityRarity).
- **`@return`** [String, nil] the entity_candidates CTE (with rarity_weighting,
preceded by the CTEs it reads); nil without named entities

### `entity_source()` <a id="method-i-entity_source"></a> <a id="entity_source-instance_method"></a>
- **`@return`** [Source] the entity source, ranked on the rarity weight
when rarity_weighting, else on entity_matches

### `from_clause()` <a id="method-i-from_clause"></a> <a id="from_clause-instance_method"></a>
- **`@return`** [String] the ranked sources, each joined (FULL OUTER JOIN) on the ids before it

### `fulltext?()` <a id="method-i-fulltext-3F"></a> <a id="fulltext?-instance_method"></a>
- **`@return`** [Boolean] true when fulltext candidates take part

### `fulltext_ctes()` <a id="method-i-fulltext_ctes"></a> <a id="fulltext_ctes-instance_method"></a>
- **`@return`** [Array<String>] tsvector_matches, trigram_matches and fulltext_candidates;
none when the fulltext source is disabled

### `initialize(rarity_weighting: false, disabled_sources: [], **parts)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `rarity_weighting` [Boolean]
- **`@param`** `disabled_sources` [Array<Symbol>]
- **`@param`** `parts` [Hash] the other members
- **`@return`** [Query] a new instance of Query

### `join_key(ids)` <a id="method-i-join_key"></a> <a id="join_key-instance_method"></a>
- **`@param`** `ids` [Array<String>] id columns of the sources already joined
- **`@return`** [String, nil] nil before any source, the one id after one,
else the first id that is not NULL

### `rarity_weighting=(value)` <a id="attribute-i-rarity_weighting="></a> <a id="rarity_weighting=-instance_method"></a>
Rank entity candidates by rarity weight (EntityRarity) instead of by how many
named entities they mention; false when not given

### `rrf_scores_cte()` <a id="method-i-rrf_scores_cte"></a> <a id="rrf_scores_cte-instance_method"></a>
- **`@return`** [String] the rrf_scores CTE, joining the ranked sources

### `select_fields()` <a id="method-i-select_fields"></a> <a id="select_fields-instance_method"></a>
- **`@return`** [Array<String>] the columns of the final SELECT

### `source_ids()` <a id="method-i-source_ids"></a> <a id="source_ids-instance_method"></a>
- **`@return`** [Array<String>] the id column of each source, in join order

### `sources()` <a id="method-i-sources"></a> <a id="sources-instance_method"></a>
- **`@return`** [Array<Source>] the sources taking part, in join order

### `tag_candidates_cte()` <a id="method-i-tag_candidates_cte"></a> <a id="tag_candidates_cte-instance_method"></a>
The nodes under the most query tags (live links and tags only), best first, so
the LIMIT keeps the strongest tag matches. A node is under a query tag when it
carries that tag or one below it, so a deeper match counts once for each level
of the query tag it shares.
- **`@return`** [String, nil] the tag_candidates CTE; nil without tags

### `tags?()` <a id="method-i-tags-3F"></a> <a id="tags?-instance_method"></a>
- **`@return`** [Boolean] true when tag candidates take part

### `to_sql()` <a id="method-i-to_sql"></a> <a id="to_sql-instance_method"></a>
- **`@return`** [String] Complete SQL query

### `vector_candidates_cte()` <a id="method-i-vector_candidates_cte"></a> <a id="vector_candidates_cte-instance_method"></a>
The nearest neighbours of the query embedding across all nodes, independent of
the fulltext and tag candidates. It has the same ORDER BY distance / LIMIT
shape as the :vector strategy, so on a large table PostgreSQL can answer it
from the HNSW index.
- **`@return`** [String, nil] the vector_candidates CTE; nil without an embedding
