# Class HTM::Models::NodeLink <a id="class-HTM-Models-NodeLink"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/models/node_link.rb |

NodeLink: how one node replaced, absorbed or derives from another.

Read a row as "from KIND to":

*   supersedes:    from is the newer state, to the state it replaced
*   merged_into:   from is a duplicate folded into to
*   archived_into: from is a cold node the digest to replaced
*   derived_from:  from rests on to (its evidence): a proposition on its
        source, a digest on what it archives

*   refers_to:     from mentions to
*   confirms:      from is evidence that upgraded to to asserted
        (prior_status keeps what to was before)

*   contradicts:   from and to conflict and both were kept

The first three are a node's history (HTM#timeline walks them through
soft-deleted nodes); the others are not. process names what made the link (see
PROCESSES).

## Constants
### `HISTORY_KINDS` <a id="constant-HISTORY_KINDS"></a> <a id="HISTORY_KINDS-constant"></a>
Not documented.

### `KINDS` <a id="constant-KINDS"></a> <a id="KINDS-constant"></a>
Not documented.

### `PROCESSES` <a id="constant-PROCESSES"></a> <a id="PROCESSES-constant"></a>
Not documented.

### `TRANSITIONS` <a id="constant-TRANSITIONS"></a> <a id="TRANSITIONS-constant"></a>
Not documented.

## Public Class Methods
### `link(from:, to:, kind:, **details)` <a id="method-c-link"></a> <a id="link-class_method"></a>
Records a link, or updates the reason, transition, robot, process and prior
status of the one already there
- **`@param`** `from` [Integer] node id the link starts at
- **`@param`** `to` [Integer] node id it points to
- **`@param`** `kind` [String, Symbol] one of KINDS
- **`@param`** `details` [Hash] reason:, transition:, robot_id:, process:, prior_status: (see .link_values)
- **`@raise`** [ArgumentError] for an unknown kind, transition, process or detail, or a self-link
- **`@return`** [NodeLink]

### `link_values(reason: nil, transition: nil, robot_id: nil, process: nil, prior_status: nil)` <a id="method-c-link_values"></a> <a id="link_values-class_method"></a>
The column values .link records besides the link's ends
- **`@param`** `reason` [String, nil] why the change was made (blank becomes nil)
- **`@param`** `transition` [String, Symbol, nil] removed, restored or changed (supersedes only)
- **`@param`** `robot_id` [Integer, nil] robot recording the link
- **`@param`** `process` [String, Symbol, nil] what made the link (one of PROCESSES)
- **`@param`** `prior_status` [String, nil] for confirms: the node's status before
- **`@raise`** [ArgumentError] for an unknown keyword
- **`@return`** [Hash] { reason:, transition:, robot_id:, process:, prior_status: }

### `unrelated_by_derivation_sql(a_sql, b_sql)` <a id="method-c-unrelated_by_derivation_sql"></a> <a id="unrelated_by_derivation_sql-class_method"></a>
SQL condition: the nodes `a_sql` and `b_sql` are not a proposition and its
source, nor two propositions of one source

Such nodes say the same thing by construction, so a nearest-neighbor search
that wants to learn something leaves them out.
- **`@param`** `a_sql` [String] SQL expression of one node id
- **`@param`** `b_sql` [String] SQL expression of the other node id
- **`@return`** [String]

## Public Instance Methods
### `newer_id()` <a id="method-i-newer_id"></a> <a id="newer_id-instance_method"></a>
The node that holds the newer state: from for supersedes, to for merged_into
and archived_into

### `older_id()` <a id="method-i-older_id"></a> <a id="older_id-instance_method"></a>
The node the change retired

### `validate()` <a id="method-i-validate"></a> <a id="validate-instance_method"></a>
Not documented.
