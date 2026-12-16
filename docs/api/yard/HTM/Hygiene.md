# Module HTM::Hygiene <a id="module-HTM-Hygiene"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/hygiene.rb |

The audit behind HTM#hygiene_audit and HTM#hygiene_clean: scores the nodes
already in memory with HTM::WriteGate and lists the ones it would have kept
out. Read-only: nothing here changes a node.

A candidate is a plain Hash:

    { node_id:, score:, reasons:, secrets:, action:, preview: }

action is :remove for noise and :review for a node that holds a secret. A node
with a secret is for a person: removing it would hide the fact that a
credential needs rotating. Its preview is nil, so the secret is never repeated
in a report; reasons and secrets hold labels only.

A file chunk is assessed for secrets only, as it was when it was loaded: a
document may legitimately hold a stack trace.

**`@example`**
```ruby
report = HTM::Hygiene.audit(limit: 100)
report[:candidates].first  # => { node_id: 42, score: 0.96, reasons: ["looks like a stack trace"], ... }
```

## Constants
### `BATCH_SIZE` <a id="constant-BATCH_SIZE"></a> <a id="BATCH_SIZE-constant"></a>
Nodes read per query

### `COLUMNS` <a id="constant-COLUMNS"></a> <a id="COLUMNS-constant"></a>
The columns an assessment needs; embeddings are never loaded

### `PREVIEW_LENGTH` <a id="constant-PREVIEW_LENGTH"></a> <a id="PREVIEW_LENGTH-constant"></a>
Characters of content shown for a noise candidate

## Public Class Methods
### `assess(row)` <a id="method-c-assess"></a> <a id="assess-class_method"></a>
- **`@param`** `row` [Hash] :content, :source_id
- **`@return`** [HTM::WriteGate::Assessment] secrets only for a file chunk

### `audit(threshold: HTM.config.write_gate_noise_threshold, limit: nil, after_id: 0, batch_size: BATCH_SIZE, stamped_only: false)` <a id="method-c-audit"></a> <a id="audit-class_method"></a>
Score active nodes and list the ones the write gate objects to
- **`@param`** `threshold` [Float] noise score a candidate needs (default: write_gate.noise_threshold)
- **`@param`** `limit` [Integer, nil] stop after this many candidates
- **`@param`** `after_id` [Integer] start after this node id (to continue an audit that hit its limit)
- **`@param`** `batch_size` [Integer] nodes read per query
- **`@param`** `stamped_only` [Boolean] list only the nodes warn mode stamped, from the
stamp, without scoring anything again
- **`@return`** [Hash] { scanned:, last_id:, candidates: } where last_id is the last node
examined (pass it as after_id to continue)

### `candidate(row, threshold:)` <a id="method-c-candidate"></a> <a id="candidate-class_method"></a>
- **`@param`** `row` [Hash] :id, :content, :source_id
- **`@param`** `threshold` [Float]
- **`@return`** [Hash, nil] the node's candidate, or nil when the gate has no objection to it

### `collect(rows, found, limit)` <a id="method-c-collect"></a> <a id="collect-class_method"></a>
- **`@param`** `rows` [Enumerable<Hash>]
- **`@param`** `found` [#call] row => candidate or nil
- **`@param`** `limit` [Integer, nil] candidates at most
- **`@return`** [Hash] { scanned:, last_id:, candidates: }

### `each_row(dataset, batch_size: BATCH_SIZE, after_id: 0)` <a id="method-c-each_row"></a> <a id="each_row-class_method"></a>
Walk a dataset in id order, one batch per query (keyset pagination), so the
table is never held in memory
- **`@param`** `dataset` [Sequel::Dataset] with an id column
- **`@param`** `batch_size` [Integer]
- **`@param`** `after_id` [Integer]
- **`@return`** [Enumerator<Hash>] the rows

### `entry(row, score:, reasons:, secrets:)` <a id="method-c-entry"></a> <a id="entry-class_method"></a>
- **`@param`** `row` [Hash] :id, :content
- **`@return`** [Hash] a candidate; a node with a secret gets action :review and no preview

### `from_stamp(row)` <a id="method-c-from_stamp"></a> <a id="from_stamp-class_method"></a>
- **`@param`** `row` [Hash] :id, :content, :metadata
- **`@return`** [Hash, nil] the candidate warn mode stamped on the node, or nil without a stamp

### `node_ids(candidates)` <a id="method-c-node_ids"></a> <a id="node_ids-class_method"></a>
- **`@param`** `candidates` [Array<Integer, Hash, #node_id>] node ids, or audit candidates (Symbol or String keys)
- **`@raise`** [HTM::ValidationError] for an entry with no positive Integer id
- **`@return`** [Array<Integer>] the node ids

### `nodes(stamped_only: false)` <a id="method-c-nodes"></a> <a id="nodes-class_method"></a>
- **`@param`** `stamped_only` [Boolean] only the nodes that carry a write gate stamp
- **`@return`** [Sequel::Dataset] active nodes, the columns an assessment needs

### `plan(node_ids, threshold: HTM.config.write_gate_noise_threshold)` <a id="method-c-plan"></a> <a id="plan-class_method"></a>
Sort the nodes a caller wants cleaned by what may happen to each, scoring
every one again: the list is not trusted to be current
- **`@param`** `node_ids` [Array<Integer>]
- **`@param`** `threshold` [Float] noise score a node needs to be removed
- **`@return`** [Hash] { remove: [candidate], secrets: [candidate], skipped: [{ node_id:, reason: }] }

### `preview(content)` <a id="method-c-preview"></a> <a id="preview-class_method"></a>
- **`@param`** `content` [String]
- **`@return`** [String] its first PREVIEW_LENGTH characters on one line

### `sort(sorted, id, row, threshold)` <a id="method-c-sort"></a> <a id="sort-class_method"></a>
Put node `id` where it belongs in `sorted` (see #plan)
- **`@param`** `sorted` [Hash] { remove:, secrets:, skipped: } (added to)
- **`@param`** `id` [Integer]
- **`@param`** `row` [Hash, nil] the active node, when there is one
- **`@param`** `threshold` [Float]
- **`@return`** [void]
