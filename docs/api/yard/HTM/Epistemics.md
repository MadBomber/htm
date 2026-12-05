# Module HTM::Epistemics <a id="module-HTM-Epistemics"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/epistemics.rb |

How each memory is known: its epistemic status, its confidence and the
evidence it rests on.

Statuses, strongest first:
*   asserted:   stated directly by the user or an authoritative source
*   extracted:  copied out of a source with no new claim (propositions, file
    chunks)
*   inferred:   concluded from other nodes (digests, rewritten merges)
*   hypothesis: recorded explicitly as unconfirmed

A node's evidence is the nodes it has derived_from links to. Asserted and
extracted nodes are direct evidence; inferred and hypothesis nodes, and any
node whose event time was inferred from its text, are indirect.

**`@example`**
```ruby
HTM::Epistemics.labels([12, 88])
# => { 12 => "[stated 2026-11-21]", 88 => "[inferred from #12, 2026-11-22, confidence 0.60]" }
```

## Constants
### `DIRECT` <a id="constant-DIRECT"></a> <a id="DIRECT-constant"></a>
Not documented.

### `STATUSES` <a id="constant-STATUSES"></a> <a id="STATUSES-constant"></a>
Not documented.

### `STRENGTH` <a id="constant-STRENGTH"></a> <a id="STRENGTH-constant"></a>
Direct statuses are equally strong; a newer extracted fact may retire an older
asserted one

### `WORDS` <a id="constant-WORDS"></a> <a id="WORDS-constant"></a>
Not documented.

## Public Class Methods
### `annotate(rows)` <a id="method-c-annotate"></a> <a id="annotate-class_method"></a>
Recall rows with each node's epistemic_status, confidence, evidence and
conflicts added
- **`@param`** `rows` [Array<Hash>] rows with an 'id' (string keys)
- **`@return`** [Array<Hash>]

### `confidence!(value, name = 'confidence')` <a id="method-c-confidence-21"></a> <a id="confidence!-class_method"></a>
- **`@param`** `value` [nil, Numeric, String] a confidence from 0.0 to 1.0
- **`@param`** `name` [String] the option name for the error message
- **`@raise`** [ValidationError] unless nil or a number from 0 to 1
- **`@return`** [Float, nil]

### `confirm(node_id, evidence:, reason: nil, confidence: nil, robot_id: nil)` <a id="method-c-confirm"></a> <a id="confirm-class_method"></a>
Upgrades a node to asserted on the strength of `evidence`, recording a
confirms link from each evidence node that keeps the prior status
- **`@param`** `node_id` [Integer] the node to confirm
- **`@param`** `evidence` [Array<Integer>] nodes that confirm it (at least one)
- **`@param`** `reason` [String, nil]
- **`@param`** `confidence` [Float, nil] the node's new confidence (unchanged when nil)
- **`@param`** `robot_id` [Integer, nil]
- **`@raise`** [ValidationError] without evidence, or for unknown evidence
- **`@raise`** [NotFoundError] when the node is not active
- **`@return`** [Hash] { node_id:, epistemic_status:, prior_status:, confidence:, evidence: }

### `confirmation_evidence!(node_id, evidence)` <a id="method-c-confirmation_evidence-21"></a> <a id="confirmation_evidence!-class_method"></a>
- **`@raise`** [ValidationError]
- **`@return`** [Array<Integer>] evidence ids, each a known node other than +node_id+

### `conflicts(ids)` <a id="method-c-conflicts"></a> <a id="conflicts-class_method"></a>
The nodes each of `ids` conflicts with (contradicts links, either way)
- **`@param`** `ids` [Array<Integer>]
- **`@return`** [Hash{Integer => Array<Integer>}]

### `direct?(node)` <a id="method-c-direct-3F"></a> <a id="direct?-class_method"></a>
- **`@param`** `node` [#epistemic_status, #time_source]
- **`@return`** [Boolean] true when the node is direct evidence: asserted or
extracted, with an event time that was not guessed from its text

### `earlier_than(nodes, time)` <a id="method-c-earlier_than"></a> <a id="earlier_than-class_method"></a>
- **`@return`** [Array] the +nodes+ that happened before +time+ (all of them when time is nil)

### `evidence(ids)` <a id="method-c-evidence"></a> <a id="evidence-class_method"></a>
The nodes each of `ids` rests on (derived_from links), lowest id first
- **`@param`** `ids` [Array<Integer>]
- **`@return`** [Hash{Integer => Array<Integer>}]

### `first_mention(nodes)` <a id="method-c-first_mention"></a> <a id="first_mention-class_method"></a>
What memory can establish about when something was first mentioned.

Direct evidence is asserted or extracted with a known event time; everything
else is indirect. The first mention is established only when no indirect
evidence points earlier than the earliest direct one.
- **`@param`** `nodes` [Array<HTM::Models::Node>] the matches to judge
- **`@return`** [Hash] { established:, earliest_direct:, earlier_indirect:, earliest_known:, matches: }
where earliest_direct is an entry (or nil), earlier_indirect a list of
entries, earliest_known the earliest event time among all matches

### `known_as(ids)` <a id="method-c-known_as"></a> <a id="known_as-class_method"></a>
- **`@return`** [Hash{Integer => Array}] [epistemic_status, confidence] of each of +ids+

### `label(node, evidence_ids = [], file_path = nil)` <a id="method-c-label"></a> <a id="label-class_method"></a>
- **`@param`** `node` [HTM::Models::Node]
- **`@param`** `evidence_ids` [Array<Integer>]
- **`@param`** `file_path` [String, nil] the file a chunk came from
- **`@return`** [String]

### `label_date(node)` <a id="method-c-label_date"></a> <a id="label_date-class_method"></a>
A node's event date, with a tilde when it was read from the content

### `labels(ids)` <a id="method-c-labels"></a> <a id="labels-class_method"></a>
Context labels for `ids`, e.g. "[stated 2026-11-21]" or "[inferred from #88,
2026-11-22, confidence 0.60]". A date read from the content is marked with a
tilde ("~2026-11-22").
- **`@param`** `ids` [Array<Integer>]
- **`@return`** [Hash{Integer => String}]

### `linked(ids, kind)` <a id="method-c-linked"></a> <a id="linked-class_method"></a>
- **`@return`** [Hash{Integer => Array<Integer>}] targets of +kind+ links from each of +ids+

### `mention_entry(node, evidence)` <a id="method-c-mention_entry"></a> <a id="mention_entry-class_method"></a>
- **`@return`** [Hash] a node as a first-mention entry

### `record_evidence(node_id, evidence_ids, process:, robot_id: nil)` <a id="method-c-record_evidence"></a> <a id="record_evidence-class_method"></a>
Links `node_id` derived_from each evidence id
- **`@param`** `node_id` [Integer]
- **`@param`** `evidence_ids` [Array<Integer>]
- **`@param`** `process` [String, Symbol] what made the links (NodeLink::PROCESSES)
- **`@param`** `robot_id` [Integer, nil]
- **`@return`** [void]

### `status!(value, name = 'status')` <a id="method-c-status-21"></a> <a id="status!-class_method"></a>
- **`@param`** `value` [String, Symbol] a status
- **`@param`** `name` [String] the option name for the error message
- **`@raise`** [ValidationError] for an unknown status
- **`@return`** [String]

### `statuses!(value)` <a id="method-c-statuses-21"></a> <a id="statuses!-class_method"></a>
- **`@param`** `value` [nil, String, Symbol, Array] statuses to keep
- **`@raise`** [ValidationError] for an unknown status
- **`@return`** [Array<String>, nil] nil when there is no filter

### `weaker?(status, other)` <a id="method-c-weaker-3F"></a> <a id="weaker?-class_method"></a>
- **`@return`** [Boolean] true when +status+ is weaker than +other+ (inferred is weaker than asserted)
