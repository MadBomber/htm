# Module HTM::Timeline <a id="module-HTM-Timeline"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/timeline.rb |

The history of a memory: the states it went through and the changes
(supersede, merge, archive) between them.

History lives in node_links (see HTM::Models::NodeLink). Retired states are
soft-deleted nodes, so a recall never returns them by accident; the timeline
walks the links through them on purpose.

A timeline is a list of entries in time order:

*   state:      { type: 'state', node_id:, content:, status:, at:,
    valid_from:,
        valid_until:, occurred_at:, recorded_at:, deleted_at: }

*   transition: { type: 'transition', kind:, transition:, at:, node_id:,
        replaces:, reason:, robot_id: }

A state's status is current (active), superseded, merged, archived or deleted
(forgotten without a history link). A transition's node_id is the node holding
the newer state and replaces the one it retired.

## Constants
### `FAR_FUTURE` <a id="constant-FAR_FUTURE"></a> <a id="FAR_FUTURE-constant"></a>
Not documented.

### `HISTORY_KINDS` <a id="constant-HISTORY_KINDS"></a> <a id="HISTORY_KINDS-constant"></a>
Not documented.

### `MAX_DEPTH` <a id="constant-MAX_DEPTH"></a> <a id="MAX_DEPTH-constant"></a>
Not documented.

### `RANK` <a id="constant-RANK"></a> <a id="RANK-constant"></a>
Sort rank: a transition at the same moment comes before the state it starts

### `RETIRED_STATUS` <a id="constant-RETIRED_STATUS"></a> <a id="RETIRED_STATUS-constant"></a>
Status of a retired node, by the kind of link that retired it

## Public Class Methods
### `entries(seed_ids, max_depth: MAX_DEPTH)` <a id="method-c-entries"></a> <a id="entries-class_method"></a>
The timeline of the history `seed_ids` belong to
- **`@param`** `seed_ids` [Array<Integer>] nodes in the history
- **`@param`** `max_depth` [Integer] links to follow at most
- **`@return`** [Array<Hash>] state and transition entries in time order

### `histories(seed_ids, max_depth: MAX_DEPTH)` <a id="method-c-histories"></a> <a id="histories-class_method"></a>
Separate timelines for `seed_ids`, one per history (seeds in the same history
share one), in the order of the seeds
- **`@param`** `seed_ids` [Array<Integer>]
- **`@param`** `max_depth` [Integer]
- **`@return`** [Array<Hash>] { node_ids: [Integer], entries: [Hash] } per history

### `history_row(node, retirement)` <a id="method-c-history_row"></a> <a id="history_row-class_method"></a>
An earlier state as a recall row
- **`@param`** `node` [HTM::Models::Node]
- **`@param`** `retirement` [Array(NodeLink, Time), nil] see #retirements

### `note(link, at)` <a id="method-c-note"></a> <a id="note-class_method"></a>
"(superseded by #41 on 2026-03-03, removed: reason)" and the like

### `older_only_sql()` <a id="method-c-older_only_sql"></a> <a id="older_only_sql-class_method"></a>
Follows a link only from the node holding the newer state to the older

### `predecessors(node_id, max_depth: MAX_DEPTH)` <a id="method-c-predecessors"></a> <a id="predecessors-class_method"></a>
The earlier states `node_id` replaced, nearest first, as recall rows
- **`@return`** [Array<Hash>]

### `retirement_notes(ids)` <a id="method-c-retirement_notes"></a> <a id="retirement_notes-class_method"></a>
Notes for the retired nodes among `ids`
- **`@param`** `ids` [Array<Integer>]
- **`@return`** [Hash{Integer => String}] node id => "(superseded by #41 on 2026-03-03: reason)"

### `retirements(ids)` <a id="method-c-retirements"></a> <a id="retirements-class_method"></a>
The link that retired each of `ids`, with when it happened
- **`@param`** `ids` [Array<Integer>]
- **`@return`** [Hash{Integer => Array(NodeLink, Time)}]

### `sort_key(entry)` <a id="method-c-sort_key"></a> <a id="sort_key-class_method"></a>
Not documented.

### `state_entry(node, retired_by)` <a id="method-c-state_entry"></a> <a id="state_entry-class_method"></a>
Not documented.

### `status(node, retired_by)` <a id="method-c-status"></a> <a id="status-class_method"></a>
current, superseded, merged, archived or deleted

### `transition_entry(link, older)` <a id="method-c-transition_entry"></a> <a id="transition_entry-class_method"></a>
Not documented.

### `transition_time(link, older)` <a id="method-c-transition_time"></a> <a id="transition_time-class_method"></a>
When a change happened: where the older state's validity ended, else when the
link was recorded

### `walk(seed_ids, max_depth: MAX_DEPTH, direction: :both)` <a id="method-c-walk"></a> <a id="walk-class_method"></a>
Node ids linked to `seed_ids` through history links, with the number of links
walked to reach each
- **`@param`** `seed_ids` [Array<Integer>] nodes to start from
- **`@param`** `max_depth` [Integer] links to follow at most (cycles stop here)
- **`@param`** `direction` [Symbol] :both, or :older for the states each seed replaced
- **`@return`** [Hash{Integer => Integer}] node id => depth

### `with_history(rows, max_depth: MAX_DEPTH)` <a id="method-c-with_history"></a> <a id="with_history-class_method"></a>
Recall rows with the states each one replaced inserted after it. Every row
gains 'status'; the earlier states also gain 'history_note' ("(superseded by
#41 on 2026-03-03: moved to Berlin)") and are soft-deleted nodes, never
returned by a plain recall.
- **`@param`** `rows` [Array<Hash>] recall rows (string keys, with 'id')
- **`@param`** `max_depth` [Integer] links to follow at most
- **`@return`** [Array<Hash>]
