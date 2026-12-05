# Class HTM::Admin::MemoryCommands::Edit <a id="class-HTM-Admin-MemoryCommands-Edit"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::Admin::MemoryCommands::Base](Base.md) |
| **Defined in** | lib/htm/admin/memory_commands/edit.rb |

Commands that change memory: remember, forget, restore, purge and tagging.
Permanent deletes ask first unless assume_yes.

**`@example`**
```ruby
HTM::Admin::MemoryCommands::Edit.new.remember("We use pgvector", tags: ["database:postgresql"])
```

## Constants
### `FORGOT` <a id="constant-FORGOT"></a> <a id="FORGOT-constant"></a>
The verb and closing hint of a forget report, by whether it was permanent

## Public Instance Methods
### `confirm(node_id, evidence:, reason: nil, confidence: nil)` <a id="method-i-confirm"></a> <a id="confirm-instance_method"></a>
Confirm a memory: upgrade it to asserted on the strength of `evidence`
- **`@param`** `node_id` [Integer]
- **`@param`** `evidence` [Array<Integer>] nodes that confirm it
- **`@param`** `reason` [String, nil]
- **`@param`** `confidence` [Float, String, nil] its new confidence
- **`@return`** [Hash] { node_id:, epistemic_status:, prior_status:, confidence:, evidence: }

### `deleted(limit: 20)` <a id="method-i-deleted"></a> <a id="deleted-instance_method"></a>
Soft-deleted nodes, newest deletions first
- **`@return`** [Hash] { count:, nodes: }

### `forget(node_ids, permanent: nil)` <a id="method-i-forget"></a> <a id="forget-instance_method"></a>
Forget nodes by id: soft delete (restorable), or permanently after
confirmation
- **`@param`** `node_ids` [Array<Integer>]
- **`@return`** [Hash, nil] { node_ids:, permanent: }, nil when cancelled

### `forget_matching(text, permanent: nil)` <a id="method-i-forget_matching"></a> <a id="forget_matching-instance_method"></a>
Forget every node whose content contains `text` (case-insensitive)
- **`@return`** [Hash, nil] { content:, node_ids:, permanent: }, nil when cancelled

### `purge(cutoff)` <a id="method-i-purge"></a> <a id="purge-instance_method"></a>
Permanently delete the nodes soft-deleted before `cutoff`, after confirmation
- **`@param`** `cutoff` [Time]
- **`@return`** [Hash, nil] { older_than:, purged: }, nil when cancelled

### `remember(content, tags: [], metadata: {}, supersedes: [], reason: nil, transition: nil, status: 'asserted', confidence: nil, evidence: [], **event_time)` <a id="method-i-remember"></a> <a id="remember-instance_method"></a>
Store `content` as a memory; its embedding and tags (and propositions, when
enabled) are generated before this returns
- **`@param`** `event_time` [Hash] occurred_at:, occurred_until:, valid_from:,
valid_until: (ISO8601 or natural language; see HTM#remember)
- **`@param`** `supersedes` [Array<Integer>] nodes this memory replaces (kept in its timeline)
- **`@param`** `reason` [String, nil] why they are wrong now
- **`@param`** `transition` [String, nil] removed, restored or changed
- **`@param`** `status` [String] asserted, extracted, inferred or hypothesis
- **`@param`** `confidence` [Float, String, nil] 0 to 1
- **`@param`** `evidence` [Array<Integer>] nodes the memory rests on
- **`@return`** [Hash] { node_id:, robot_name:, superseded:, epistemic_status:, confidence:, evidence:,
tags:, occurred_at:, created_at:, content: }

### `restore(node_ids)` <a id="method-i-restore"></a> <a id="restore-instance_method"></a>
Restore soft-deleted nodes
- **`@raise`** [ArgumentError] when a node is not soft-deleted
- **`@return`** [Hash] { node_ids: }

### `tag(node_id, tags)` <a id="method-i-tag"></a> <a id="tag-instance_method"></a>
Add hierarchical tags to a node (parents are created too)
- **`@return`** [Hash] { node_id:, tags: } with every tag the node now has

### `untag(node_id, tag)` <a id="method-i-untag"></a> <a id="untag-instance_method"></a>
Remove one tag from a node (its parent and child tags stay)
- **`@raise`** [HTM::Admin::Error] when the node does not carry +tag+
- **`@return`** [Hash] { node_id:, tags: }
