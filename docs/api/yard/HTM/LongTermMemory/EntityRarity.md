# Module HTM::LongTermMemory::EntityRarity <a id="module-HTM-LongTermMemory-EntityRarity"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/long_term_memory/entity_rarity.rb |

Rarity weighting of hybrid search's entity source (entity.rarity_weighting)

Without it the entity source ranks a node by how many of the entities the
query names it mentions, so an entity mentioned in most of the corpus counts
as much as one mentioned in three nodes. With it each named entity has a
weight that falls as its mention count rises, and a node is ranked by the sum
of the weights of the named entities it mentions.

The weight is a smoothed inverse document frequency:

    weight = ln(1 + total / mentions)

*   total: the active nodes in memory
*   mentions: the active nodes mentioning the entity's family (the entity and
    everything merged into it), counted as htm.entities counts them
    (HTM::Models::Entity::MENTIONS_SQL)

An entity every node mentions still weighs ln(2), never zero, so no named
entity is dropped and a node mentioning two of them outranks a node mentioning
one. Both numbers describe the whole active corpus, not the filters of one
recall, so a weight is the same in every recall. The arithmetic is numeric,
not floating point: nodes mentioning the same entities get exactly the same
sum and share a rank.

Everything here builds SQL for the one hybrid search statement; nothing runs a
query of its own.

## Constants
### `WEIGHT_COLUMN` <a id="constant-WEIGHT_COLUMN"></a> <a id="WEIGHT_COLUMN-constant"></a>
The column of entity_candidates the entity source ranks on

## Public Class Methods
### `candidates_cte(additional_sql_n:, candidate_limit:)` <a id="method-c-candidates_cte"></a> <a id="candidates_cte-class_method"></a>
The nodes mentioning the named entities, the heaviest first, so the LIMIT
keeps the nodes of rare entities when a common one has more nodes than fit. A
node counts each named entity once, however many of its family's names it
writes.
- **`@param`** `additional_sql_n` [String] Extra WHERE conditions (with 'n.' alias)
- **`@param`** `candidate_limit` [Integer] Max candidates
- **`@return`** [String] the entity_candidates CTE, with entity_matches (how
many named entities the node mentions) and entity_weight

### `ctes(entity_values:, additional_sql_n:, candidate_limit:)` <a id="method-c-ctes"></a> <a id="ctes-class_method"></a>
- **`@param`** `entity_values` [String] see #named_cte
- **`@param`** `additional_sql_n` [String] see #candidates_cte
- **`@param`** `candidate_limit` [Integer] see #candidates_cte
- **`@return`** [String] entity_named, entity_weights and entity_candidates,
as one entry of a WITH list

### `mention_counts_sql()` <a id="method-c-mention_counts_sql"></a> <a id="mention_counts_sql-class_method"></a>
- **`@return`** [String] SQL giving root_id and mention_count for each
named entity, by the definition HTM::Models::Entity uses

### `named_cte(entity_values)` <a id="method-c-named_cte"></a> <a id="named_cte-class_method"></a>
- **`@param`** `entity_values` [String] "(member id, entity id), ..." rows, see EntitySignal.values
- **`@return`** [String] the entity_named CTE: each member of a named
entity's family with that entity

### `weight_sql(total, mentions)` <a id="method-c-weight_sql"></a> <a id="weight_sql-class_method"></a>
- **`@param`** `total` [String, Integer] SQL for the number of active nodes
- **`@param`** `mentions` [String, Integer] SQL for the number of them mentioning the entity (1 or more)
- **`@return`** [String] SQL for the entity's weight, a numeric above ln(2) - 1e-16

### `weights_cte()` <a id="method-c-weights_cte"></a> <a id="weights_cte-class_method"></a>
MATERIALIZED, so each weight is computed once per entity, not once per mention
the candidates read.
- **`@return`** [String] the entity_weights CTE: the weight of each named
entity an active node mentions, read from entity_named
