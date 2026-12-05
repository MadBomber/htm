# Module HTM::Robots::Actions <a id="module-HTM-Robots-Actions"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/robots/actions.rb |

The changes the robot teams make to memory, as plain database operations.

Robots reach these only through their tools (see Tools); keeping the
operations here, free of any LLM code, lets each one be tested against the
database on its own. Removals are soft deletes, so HTM's restore and
purge_deleted work on what the robots remove.

## Constants
### `VERSION_COLUMNS` <a id="constant-VERSION_COLUMNS"></a> <a id="VERSION_COLUMNS-constant"></a>
Columns a version node copies from the node it records

## Public Class Methods
### `absorb_node(keep, drop)` <a id="method-c-absorb_node"></a> <a id="absorb_node-class_method"></a>
Moves `drop`'s tags, robot links and access count onto `keep`

### `active_node!(id)` <a id="method-c-active_node-21"></a> <a id="active_node!-class_method"></a>
Not documented.

### `archive_nodes(htm:, node_ids:, summary:)` <a id="method-c-archive_nodes"></a> <a id="archive_nodes-class_method"></a>
Replaces cold nodes with one digest node that summarizes them

The digest's event span runs from the earliest archived event to the latest,
so a timeframe search still finds what it summarizes. Each archived node is
linked archived_into the digest.
- **`@param`** `htm` [HTM] Instance the digest is remembered through (its robot owns the digest)
- **`@param`** `node_ids` [Array<Integer>] Nodes to archive
- **`@param`** `summary` [String] The digest's content
- **`@return`** [Hash] :digest node id and :archived ids

### `close_validity(stale, current)` <a id="method-c-close_validity"></a> <a id="close_validity-class_method"></a>
Ends `stale`'s validity where `current`'s begins, when that is after `stale`
began and `stale` has no end yet

### `fold_node(keep, drop, robot_id)` <a id="method-c-fold_node"></a> <a id="fold_node-class_method"></a>
Moves `drop` into `keep`, then retires it, linked merged_into `keep`

### `merge_metadata(node_id, values)` <a id="method-c-merge_metadata"></a> <a id="merge_metadata-class_method"></a>
Merges `values` into a node's metadata without touching updated_at, so
bookkeeping never looks like a content change
- **`@param`** `node_id` [Integer]
- **`@param`** `values` [Hash]
- **`@return`** [Integer] rows updated

### `merge_nodes(keep_id:, drop_ids:, content: nil, robot_id: nil)` <a id="method-c-merge_nodes"></a> <a id="merge_nodes-class_method"></a>
Merges duplicate nodes into one

The kept node takes the dropped nodes' tags, robot links and access counts,
and its event span widens to cover theirs; with `content` it is rewritten and
re-embedded and re-tagged, and its old wording is kept as a soft-deleted
version node it supersedes (transition changed). Dropped nodes are
soft-deleted and linked merged_into the kept node.
- **`@param`** `keep_id` [Integer] Node that survives
- **`@param`** `drop_ids` [Array<Integer>] Nodes folded into it
- **`@param`** `content` [String, nil] Rewritten content for the kept node
- **`@param`** `robot_id` [Integer, nil] Robot recording the links
- **`@raise`** [ArgumentError]
- **`@return`** [Hash] :kept and :dropped node ids

### `merge_tags(from:, into:)` <a id="method-c-merge_tags"></a> <a id="merge_tags-class_method"></a>
Folds tag `from` (and its descendants) into tag `into`

from:a:b becomes into:a:b; every node tagged with a moved tag is tagged with
its new name (and that name's ancestors), and the old tags and their links are
soft-deleted.
- **`@param`** `from` [String] Tag name to retire
- **`@param`** `into` [String] Tag name that replaces it
- **`@raise`** [ArgumentError] when the merge is meaningless or circular
- **`@return`** [Hash] :tags_retired and :links_moved counts

### `move_robot_link(link, keep_id)` <a id="method-c-move_robot_link"></a> <a id="move_robot_link-class_method"></a>
Points `link` at node `keep_id`, folding it into the robot's existing link to
that node when there is one

### `relink(link, targets)` <a id="method-c-relink"></a> <a id="relink-class_method"></a>
Links `link`'s node to each tag in `targets`, then soft-deletes `link`

### `relink_nodes(old_tag, targets)` <a id="method-c-relink_nodes"></a> <a id="relink_nodes-class_method"></a>
Links every node tagged `old_tag` to the `targets` chain; returns links moved

### `retire_node(node, **link)` <a id="method-c-retire_node"></a> <a id="retire_node-class_method"></a>
Records the history link (see HTM::Models::NodeLink.link) and soft-deletes the
node it retires

### `retire_tag(old_tag, move)` <a id="method-c-retire_tag"></a> <a id="retire_tag-class_method"></a>
Relinks `old_tag`'s nodes to its new name and soft-deletes it; returns links
moved

### `rewrite_content(keep, content, robot_id: nil)` <a id="method-c-rewrite_content"></a> <a id="rewrite_content-class_method"></a>
New content means a new hash, embedding and tag set; the old wording survives
as a soft-deleted version node `keep` supersedes
- **`@raise`** [ArgumentError]

### `save_version(id)` <a id="method-c-save_version"></a> <a id="save_version-class_method"></a>
Copies node `id` as it stands into a soft-deleted node whose validity ends
now; returns the copy's id

### `shared_tags(nodes)` <a id="method-c-shared_tags"></a> <a id="shared_tags-class_method"></a>
Tag names every node carries

### `supersede_node(stale_id:, current_id:, reason:, transition: nil, robot_id: nil)` <a id="method-c-supersede_node"></a> <a id="supersede_node-class_method"></a>
Retires a node whose facts a newer node contradicts

The stale node's state stops being valid when the current one starts (its
valid_until is set), so recall(as_of:) before that moment still finds it once
restored, and the history keeps the boundary. The change is recorded as a
node_links row: current supersedes stale.
- **`@param`** `stale_id` [Integer] Node holding the outdated statement
- **`@param`** `current_id` [Integer] Node holding the current statement
- **`@param`** `reason` [String] Why the stale node is wrong now
- **`@param`** `transition` [String, Symbol, nil] removed, restored or changed
- **`@param`** `robot_id` [Integer, nil] Robot recording the change
- **`@raise`** [ArgumentError] for a self-supersede, an inactive node or an unknown transition
- **`@return`** [Hash] :superseded and :by node ids

### `validate_archive!(nodes, summary)` <a id="method-c-validate_archive-21"></a> <a id="validate_archive!-class_method"></a>
- **`@raise`** [ArgumentError] unless there are two nodes and a summary

### `widen_span(keep, drops)` <a id="method-c-widen_span"></a> <a id="widen_span-class_method"></a>
Stretches `keep`'s event span over `drops`' (earliest start, latest end),
without touching updated_at
