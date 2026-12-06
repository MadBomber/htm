# Module HTM::Admin::EnrichCommands <a id="module-HTM-Admin-EnrichCommands"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/admin/enrich_commands.rb |

The `htm enrich ...` commands: catch up on, inspect and redo the work HTM's
background jobs do for each node (embeddings, tags, entities, propositions).

## Constants
### `ENTITIES_OFF` <a id="constant-ENTITIES_OFF"></a> <a id="ENTITIES_OFF-constant"></a>
What process_all says instead of extracting entities while entity.enabled is
off

### `ONTOLOGY_SIZE` <a id="constant-ONTOLOGY_SIZE"></a> <a id="ONTOLOGY_SIZE-constant"></a>
Existing tags offered to the tag extractor as ontology context

### `STALE_AFTER` <a id="constant-STALE_AFTER"></a> <a id="STALE_AFTER-constant"></a>
Nodes older than this without an embedding or tags count as failed

## Public Class Methods
### `checked(name)` <a id="method-c-checked"></a> <a id="checked-class_method"></a>
Runs the process command `name` and checks what it did (see succeeded!)
- **`@param`** `name` [Symbol] :process_tags, :process_all, :reprocess_embeddings, ...
- **`@raise`** [HTM::Admin::Error] when it failed on every node
- **`@return`** [Hash, nil, Array<Hash, nil>] the command's counts

### `clear_all(input: $stdin, out: $stdout)` <a id="method-c-clear_all"></a> <a id="clear_all-class_method"></a>
Clear every embedding and tag, after confirmation
- **`@return`** [Boolean, nil] true once cleared, nil when cancelled

### `coverage_shares(total, with_embeddings, with_tags)` <a id="method-c-coverage_shares"></a> <a id="coverage_shares-class_method"></a>
- **`@return`** [Hash{String => Integer}] node counts with and without embeddings and tags, by label

### `entity_shares()` <a id="method-c-entity_shares"></a> <a id="entity_shares-class_method"></a>
- **`@return`** [Hash{String => Integer}] nodes that mention an entity, and nodes process_entities
would extract from (no mention, not yet examined, not a proposition), by label

### `failed(out: $stdout, now: Time.now)` <a id="method-c-failed"></a> <a id="failed-class_method"></a>
Print nodes older than STALE_AFTER still missing an embedding or tags

### `nodes_without_embeddings()` <a id="method-c-nodes_without_embeddings"></a> <a id="nodes_without_embeddings-class_method"></a>
- **`@return`** [Sequel::Dataset] active nodes with no embedding

### `nodes_without_propositions(processed_ids = proposition_source_ids)` <a id="method-c-nodes_without_propositions"></a> <a id="nodes_without_propositions-class_method"></a>
- **`@return`** [Sequel::Dataset] non-proposition nodes no proposition points back to

### `nodes_without_tags()` <a id="method-c-nodes_without_tags"></a> <a id="nodes_without_tags-class_method"></a>
- **`@return`** [Sequel::Dataset] active nodes with no active tag link

### `none_pending(out, what)` <a id="method-c-none_pending"></a> <a id="none_pending-class_method"></a>
Not documented.

### `prepare!()` <a id="method-c-prepare-21"></a> <a id="prepare!-class_method"></a>
Not documented.

### `print_share(out, label, part, whole)` <a id="method-c-print_share"></a> <a id="print_share-class_method"></a>
Not documented.

### `print_stale(dataset, missing, out, now)` <a id="method-c-print_stale"></a> <a id="print_stale-class_method"></a>
Not documented.

### `print_tag_breakdown(names, nodes_with_tags, out)` <a id="method-c-print_tag_breakdown"></a> <a id="print_tag_breakdown-class_method"></a>
Not documented.

### `process(dataset, title, what, out)` <a id="method-c-process"></a> <a id="process-class_method"></a>
Run the block over `dataset` under a progress bar and report the counts

### `process_all(out: $stdout)` <a id="method-c-process_all"></a> <a id="process_all-class_method"></a>
Run every process_* command in turn
- **`@return`** [Array<Hash, nil>] each step's counts ({ ok:, failed: }; nil when it had nothing to do)

### `process_embeddings(out: $stdout)` <a id="method-c-process_embeddings"></a> <a id="process_embeddings-class_method"></a>
Generate embeddings for nodes that have none
- **`@return`** [Hash, nil] { ok:, failed: }, nil when nothing was pending

### `process_enabled_entities(out: $stdout)` <a id="method-c-process_enabled_entities"></a> <a id="process_enabled_entities-class_method"></a>
process_entities as a step of process_all: skipped, with a line saying so,
while entity.enabled is off
- **`@return`** [Hash, nil] { ok:, failed: }, nil when nothing was pending or the step was skipped

### `process_entities(out: $stdout)` <a id="method-c-process_entities"></a> <a id="process_entities-class_method"></a>
Extract entities for the nodes that mention none and have not been examined
yet (propositions inherit theirs). A node found to name no entity is stamped
as examined and is not tried again.

It runs whether or not entity.enabled is on: asking for it by name is enough.
- **`@return`** [Hash, nil] { ok:, failed: }, nil when nothing was pending

### `process_propositions(out: $stdout)` <a id="method-c-process_propositions"></a> <a id="process_propositions-class_method"></a>
Extract propositions for nodes not yet processed
- **`@return`** [Hash, nil] { ok:, failed:, created: }, nil when nothing was pending

### `process_tags(out: $stdout)` <a id="method-c-process_tags"></a> <a id="process_tags-class_method"></a>
Extract tags for nodes that have none
- **`@return`** [Hash, nil] { ok:, failed: }, nil when nothing was pending

### `proposition_source_ids()` <a id="method-c-proposition_source_ids"></a> <a id="proposition_source_ids-class_method"></a>
- **`@return`** [Array<Integer>] ids of nodes that already have proposition nodes

### `reprocess_embeddings(input: $stdin, out: $stdout)` <a id="method-c-reprocess_embeddings"></a> <a id="reprocess_embeddings-class_method"></a>
Regenerate the embedding of every node, after confirmation
- **`@return`** [Hash, nil] { ok:, failed: }, nil when cancelled or there are no nodes

### `stats(out: $stdout)` <a id="method-c-stats"></a> <a id="stats-class_method"></a>
Print node and tag coverage

### `succeeded!(results)` <a id="method-c-succeeded-21"></a> <a id="succeeded!-class_method"></a>
Checks what process commands returned: one that processed no node and failed
on at least one did not do its work
- **`@param`** `results` [Hash, nil, Array<Hash, nil>] a command's counts ({ ok:, failed: }), or several commands'
- **`@raise`** [HTM::Admin::Error] when a command failed on every node
- **`@return`** [Hash, nil, Array<Hash, nil>] +results+

### `tag!(node)` <a id="method-c-tag-21"></a> <a id="tag!-class_method"></a>
Extract tags for `node` (with recent tags as ontology context), link them, and
rebuild the node's tag co-occurrence links as GenerateTagsJob does

### `tag_depth_counts(names)` <a id="method-c-tag_depth_counts"></a> <a id="tag_depth_counts-class_method"></a>
- **`@return`** [Hash{Integer => Integer}] tag count per depth (colons in the name), by depth
