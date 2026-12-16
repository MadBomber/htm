# Module HTM::NearDuplicate <a id="module-HTM-NearDuplicate"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/near_duplicate.rb |

Write-time merge of near-duplicate memories, without an LLM.

When a node's embedding is stored (GenerateEmbeddingJob), its nearest
neighbors at or below dedup.max_distance (cosine) are looked at, nearest
first; the first one that passes the checks is merged with it through
HTM::NodeMerge.fold, the code the consolidator's merge uses. The richer text
survives (Wording.richer_first), the other is soft-deleted and linked
merged_into it, and the survivor's restated_count takes the other's. Off
unless dedup.enabled.

It is conservative; whatever it leaves alone the consolidator team can still
judge with an LLM. A pair is merged only when

*   neither is a file chunk or a proposition of one (file re-sync owns those),
*   both are propositions or neither is, and they are not propositions of one
    source (so a proposition never meets its own source, nor the node its
    source was merged into),
*   both are known the same direct way (asserted or extracted) and neither has
    a closed validity (valid_until),
*   their entities do not disagree (HTM::EntityAgreement); with entity
    extraction on, both must have had their entities examined first, and the
    check runs again when the entities job finishes (.after_entities),
*   their texts do not differ in numbers, negation or weekday and month names
    (Wording.conflict?).

The search and the merge run in one transaction under the merge lock
(HTM::NodeMerge.lock), and the nodes are read after the lock is taken: two
embedding jobs for near-identical nodes give one merge, because the second
finds its node already folded, or its neighbor gone.

**`@example`**
```ruby
HTM::NearDuplicate.merge(node.id)  # => { kept: 12, dropped: 15, distance: 0.031 } or nil
```

## Constants
### `CANDIDATES` <a id="constant-CANDIDATES"></a> <a id="CANDIDATES-constant"></a>
Neighbors within dedup.max_distance examined for one node

### `PROCESS` <a id="constant-PROCESS"></a> <a id="PROCESS-constant"></a>
What the merged_into links of these merges name as their process

## Public Class Methods
### `after_entities(source, config: HTM.config)` <a id="method-c-after_entities"></a> <a id="after_entities-class_method"></a>
Tries the merge again for a source node and its propositions once the source's
entities are known. With entity extraction on, the merge at embedding time
waits for them (see .entities_settled?); this is where it happens instead.
Does nothing with extraction or dedup off.
- **`@param`** `source` [HTM::Models::Node] a node whose entities were just examined, or whose
propositions were just stored
- **`@param`** `config` [HTM::Config]
- **`@return`** [Array<Hash>] the merges made (see .merge)

### `eligible_sql(table)` <a id="method-c-eligible_sql"></a> <a id="eligible_sql-class_method"></a>
SQL condition: the node aliased `table` may take part in a write-time merge:
active, embedded, directly known, with no closed validity, and neither a file
chunk nor a proposition of one
- **`@param`** `table` [String] alias of nodes
- **`@return`** [String]

### `entities_settled?(node)` <a id="method-c-entities_settled-3F"></a> <a id="entities_settled?-class_method"></a>
Whether `node`'s entity mentions are final, so EntityAgreement can judge it: a
plain node once the entities job has examined it, a proposition once every
source of it has been (it then takes the entities it names from them, which
needs no LLM call).
- **`@param`** `node` [HTM::Models::Node]
- **`@return`** [Boolean]

### `examined?(node_ids)` <a id="method-c-examined-3F"></a> <a id="examined?-class_method"></a>
- **`@param`** `node_ids` [Array<Integer>] nodes, soft-deleted ones included
- **`@return`** [Boolean] true when the entities job has stamped every one

### `fold_pair(node, other, distance)` <a id="method-c-fold_pair"></a> <a id="fold_pair-class_method"></a>
Folds the poorer of two nodes into the richer one
- **`@param`** `node` [HTM::Models::Node]
- **`@param`** `other` [HTM::Models::Node]
- **`@param`** `distance` [Float] their cosine distance, recorded in the link's reason
- **`@return`** [Hash] { kept:, dropped:, distance: }

### `match_for(node, config: HTM.config)` <a id="method-c-match_for"></a> <a id="match_for-class_method"></a>
The nearest neighbor `node` may be merged with
- **`@param`** `node` [HTM::Models::Node]
- **`@param`** `config` [HTM::Config]
- **`@return`** [Hash, nil] { node:, distance: }

### `merge(node_id, config: HTM.config)` <a id="method-c-merge"></a> <a id="merge-class_method"></a>
Merges node `node_id` with its nearest near-duplicate, if it has one
- **`@param`** `node_id` [Integer]
- **`@param`** `config` [HTM::Config]
- **`@return`** [Hash, nil] { kept:, dropped:, distance: }; nil when the
feature is off, the node is not eligible or nothing passed the checks

### `merge_safely(node_id)` <a id="method-c-merge_safely"></a> <a id="merge_safely-class_method"></a>
.merge for a background job: a failure is logged, never raised, so a node that
could not be merged still gets the rest of its enrichment
- **`@param`** `node_id` [Integer]
- **`@return`** [Hash, nil] as .merge; nil after a failure

### `neighbors(node_id, max_distance:, limit: CANDIDATES)` <a id="method-c-neighbors"></a> <a id="neighbors-class_method"></a>
The nodes node `node_id` may be merged with, nearest first

Both the node and its neighbors must be eligible (see .eligible_sql), of one
kind (.same_kind_sql) and not propositions of one source.
- **`@param`** `node_id` [Integer]
- **`@param`** `max_distance` [Float] cosine distance
- **`@param`** `limit` [Integer] most neighbors returned
- **`@return`** [Array<Hash>] :id and :distance of each; [] when the node is not eligible

### `refusal(node, other, config: HTM.config)` <a id="method-c-refusal"></a> <a id="refusal-class_method"></a>
Why two nodes close enough to merge are left alone
- **`@param`** `node` [HTM::Models::Node]
- **`@param`** `other` [HTM::Models::Node]
- **`@param`** `config` [HTM::Config]
- **`@return`** [Symbol, nil] :entities_pending, :entities_disagree, :wording; nil when they may merge

### `same_kind_sql(first, second)` <a id="method-c-same_kind_sql"></a> <a id="same_kind_sql-class_method"></a>
SQL condition: the nodes aliased `first` and `second` are known the same way,
have embeddings of one dimension, and are both propositions (stored by the
propositions job) or both not
- **`@param`** `first` [String] alias of nodes
- **`@param`** `second` [String] alias of nodes
- **`@return`** [String]
