# Module HTM::Robots::Actions <a id="module-HTM-Robots-Actions"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/robots/actions.rb, lib/htm/robots/entity_actions.rb, lib/htm/robots/profile_actions.rb |

The profile keeper's changes (see actions.rb for the others). Each writes
through HTM::Profile::Writer, the path HTM#profile_add takes, so a robot is
held to the same limits as a person, and each is told which memory it acts on:
that memory becomes a source of what is written, so nothing enters a profile
without one. A removal is a soft delete, undone by HTM#profile_restore.

## Constants
### `DIRECT_STATUSES` <a id="constant-DIRECT_STATUSES"></a> <a id="DIRECT_STATUSES-constant"></a>
How a memory must be known to change a profile: said or extracted from what
was said, never inferred or supposed

### `ENTITY_TEAM` <a id="constant-ENTITY_TEAM"></a> <a id="ENTITY_TEAM-constant"></a>
The team whose reviews of entity pairs are stamped by default

### `PROFILE_TEAM` <a id="constant-PROFILE_TEAM"></a> <a id="PROFILE_TEAM-constant"></a>
The team whose reviews of (memory, entity) cases are stamped by default

### `VERSION_COLUMNS` <a id="constant-VERSION_COLUMNS"></a> <a id="VERSION_COLUMNS-constant"></a>
Columns a version node copies from the node it records

## Public Class Methods
### `active_entity!(id)` <a id="method-c-active_entity-21"></a> <a id="active_entity!-class_method"></a>
- **`@raise`** [ArgumentError] when there is no such entity
- **`@return`** [HTM::Models::Entity]

### `active_node!(id)` <a id="method-c-active_node-21"></a> <a id="active_node!-class_method"></a>
Not documented.

### `add_profile_entry(entity_id:, node_id:, kind:, content:, robot_id: nil)` <a id="method-c-add_profile_entry"></a> <a id="add_profile_entry-class_method"></a>
Adds an entry to an entity's profile, with the memory as its source
- **`@param`** `entity_id` [Integer] the entity the profile is about
- **`@param`** `node_id` [Integer] the memory the entry comes from
- **`@param`** `kind` [String] identity, attribute, relationship or instruction
- **`@param`** `content` [String] the statement
- **`@param`** `robot_id` [Integer, nil] the robot acting
- **`@raise`** [ArgumentError] for an unknown entity, a memory that is gone or not
directly known, or a write the profile's rules refuse (with the reason)
- **`@return`** [Hash] :added entry id, its :kind, :content and :sources

### `alias_entity(entity_id:, alias_text:)` <a id="method-c-alias_entity"></a> <a id="alias_entity-class_method"></a>
Records another spelling of an entity
- **`@param`** `entity_id` [Integer]
- **`@param`** `alias_text` [String] the other spelling
- **`@raise`** [ArgumentError] for an unknown entity, a blank alias, the entity's
own name, or a spelling another entity of the type already goes by
- **`@return`** [Hash] :entity id and its :aliases afterwards

### `archive_into(digest_id, nodes, robot_id)` <a id="method-c-archive_into"></a> <a id="archive_into-class_method"></a>
Retires `nodes` into digest `digest_id`, which rests on them; returns their
ids

### `archive_nodes(htm:, node_ids:, summary:, confidence: nil)` <a id="method-c-archive_nodes"></a> <a id="archive_nodes-class_method"></a>
Replaces cold nodes with one digest node that summarizes them

The digest's event span runs from the earliest archived event to the latest,
so a timeframe search still finds what it summarizes. Each archived node is
linked archived_into the digest. The digest is inferred (the robot's summary)
and rests (derived_from) on the nodes it archives.
- **`@param`** `htm` [HTM] Instance the digest is remembered through (its robot owns the digest)
- **`@param`** `node_ids` [Array<Integer>] Nodes to archive
- **`@param`** `summary` [String] The digest's content
- **`@param`** `confidence` [Float, nil] How sure the robot is the digest is faithful (0 to 1)
- **`@return`** [Hash] :digest node id and :archived ids

### `canonical_entity!(id)` <a id="method-c-canonical_entity-21"></a> <a id="canonical_entity!-class_method"></a>
- **`@raise`** [ArgumentError] when it is unknown or already merged
- **`@return`** [HTM::Models::Entity] an entity that stands for itself

### `close_validity(stale, current)` <a id="method-c-close_validity"></a> <a id="close_validity-class_method"></a>
Ends `stale`'s validity where `current`'s begins, when that is after `stale`
began and `stale` has no end yet

### `confidence!(value)` <a id="method-c-confidence-21"></a> <a id="confidence!-class_method"></a>
- **`@raise`** [ArgumentError] for anything but nil or a number from 0 to 1
- **`@return`** [Float, nil] a valid confidence

### `direct_node!(node_id)` <a id="method-c-direct_node-21"></a> <a id="direct_node!-class_method"></a>
- **`@raise`** [ArgumentError] when it is gone, or only inferred or supposed
- **`@return`** [Integer] the id of an active memory that is directly known

### `drop_ids!(keep_id, drop_ids)` <a id="method-c-drop_ids-21"></a> <a id="drop_ids!-class_method"></a>
- **`@raise`** [ArgumentError] when that leaves none
- **`@return`** [Array<Integer>] +drop_ids+ as Integers, less +keep_id+

### `edit_profile_entry(entity_id:, entry_id:, node_id:, content:)` <a id="method-c-edit_profile_entry"></a> <a id="edit_profile_entry-class_method"></a>
Rewrites an entry of an entity's profile and adds the memory to its sources
- **`@param`** `entity_id` [Integer] the entity the profile is about
- **`@param`** `entry_id` [Integer] the entry to rewrite
- **`@param`** `node_id` [Integer] the memory that calls for the change
- **`@param`** `content` [String] the new statement
- **`@raise`** [ArgumentError] as for .add_profile_entry, and for an entry of another profile
- **`@return`** [Hash] :edited entry id, its :content and :sources

### `enqueue_after_commit(node_id, jobs)` <a id="method-c-enqueue_after_commit"></a> <a id="enqueue_after_commit-class_method"></a>
Queues `jobs` for a node once the transaction commits: they may run on another
connection, which must see the change

### `keep_entities_separate(entity_ids:, team: ENTITY_TEAM)` <a id="method-c-keep_entities_separate"></a> <a id="keep_entities_separate-class_method"></a>
Records that two entities are different things, so the pair is not examined
again
- **`@param`** `entity_ids` [Array<Integer>] the two entities
- **`@param`** `team` [String] the team the decision is recorded for
- **`@raise`** [ArgumentError] unless there are two distinct known entities,
neither of them merged (a merged pair is no longer two records)
- **`@return`** [Hash] :separate with the two entity ids, lower first

### `merge_entities(from_id:, into_id:)` <a id="method-c-merge_entities"></a> <a id="merge_entities-class_method"></a>
Merges one entity into another: the merged entity's names, aliases and
mentions from now on stand for the target
- **`@param`** `from_id` [Integer] Entity to merge away (must stand for itself)
- **`@param`** `into_id` [Integer] Entity that stands for it afterwards
- **`@raise`** [ArgumentError] for an unknown or already merged entity, a merge into itself, or entities of two types
- **`@return`** [Hash] :merged and :into entity ids (:into is the target's canonical entity)

### `merge_metadata(node_id, values)` <a id="method-c-merge_metadata"></a> <a id="merge_metadata-class_method"></a>
Merges `values` into a node's metadata without touching updated_at, so
bookkeeping never looks like a content change
- **`@param`** `node_id` [Integer]
- **`@param`** `values` [Hash]
- **`@return`** [Integer] rows updated

### `merge_nodes(keep_id:, drop_ids:, content: nil, robot_id: nil)` <a id="method-c-merge_nodes"></a> <a id="merge_nodes-class_method"></a>
Merges duplicate nodes into one

The kept node takes the dropped nodes' tags, robot links, access counts and
restated counts, and its event span widens to cover theirs
(HTM::NodeMerge.fold, under the merge lock, so two merges of the same nodes
cannot both happen); with `content` it is rewritten and re-embedded and
re-tagged, and its old wording is kept as a soft-deleted version node it
supersedes (transition changed). Entity mentions follow the wording: the kept
node takes the dropped nodes' mentions that its content names
(HTM::NodeMerge.absorb_node), and when it is rewritten its mentions are
renewed (renew_mentions). Rewritten content is the robot's own conclusion: the
kept node becomes inferred, takes the lowest confidence among the merged nodes
and rests (derived_from) on the version node and the dropped nodes. Dropped
nodes are soft-deleted and linked merged_into the kept node.
- **`@param`** `keep_id` [Integer] Node that survives
- **`@param`** `drop_ids` [Array<Integer>] Nodes folded into it
- **`@param`** `content` [String, nil] Rewritten content for the kept node
- **`@param`** `robot_id` [Integer, nil] Robot recording the links
- **`@return`** [Hash] :kept and :dropped node ids

### `merge_tags(from:, into:)` <a id="method-c-merge_tags"></a> <a id="merge_tags-class_method"></a>
Folds tag `from` (and its descendants) into tag `into`

from:a:b becomes into:a:b; every node tagged with a moved tag is tagged with
its new name, and the old tags and their links are soft-deleted.
- **`@param`** `from` [String] Tag name to retire
- **`@param`** `into` [String] Tag name that replaces it
- **`@raise`** [ArgumentError] when the merge is meaningless or circular
- **`@return`** [Hash] :tags_retired and :links_moved counts

### `profile_entry!(entity_id, entry_id)` <a id="method-c-profile_entry-21"></a> <a id="profile_entry!-class_method"></a>
- **`@raise`** [ArgumentError] when the profile holds no such entry
- **`@return`** [HTM::Profile::Entry] the entry, when it is part of the entity's profile

### `profile_write()` <a id="method-c-profile_write"></a> <a id="profile_write-class_method"></a>
Runs a profile change; what the profile's rules refuse comes back as the
ArgumentError a tool reports to its robot

### `profiled_entity!(entity_id)` <a id="method-c-profiled_entity-21"></a> <a id="profiled_entity!-class_method"></a>
- **`@raise`** [HTM::NotFoundError] when there is no such entity
- **`@return`** [HTM::Models::Entity] the canonical entity of +entity_id+

### `record_conflict(node_ids:, reason:, robot_id: nil, process: :contradiction_detector)` <a id="method-c-record_conflict"></a> <a id="record_conflict-class_method"></a>
Records that two memories conflict and both stay: neither is clearly newer or
more directly known, so a person (or later evidence) decides. The link is
node_links kind contradicts.
- **`@param`** `node_ids` [Array<Integer>] the two conflicting nodes
- **`@param`** `reason` [String] what they disagree about
- **`@param`** `robot_id` [Integer, nil] Robot recording the conflict
- **`@param`** `process` [String, Symbol] what found it (NodeLink::PROCESSES)
- **`@raise`** [ArgumentError] unless there are two distinct active nodes
- **`@return`** [Hash] :conflict with the two node ids

### `refuse_clash!(content_hash, keep_id)` <a id="method-c-refuse_clash-21"></a> <a id="refuse_clash!-class_method"></a>
- **`@raise`** [ArgumentError] when a node other than +keep_id+ already holds +content_hash+

### `refuse_taken_alias!(entity, text)` <a id="method-c-refuse_taken_alias-21"></a> <a id="refuse_taken_alias!-class_method"></a>
- **`@raise`** [ArgumentError] when another entity of the type is named, or
has an alias, +text+

### `refuse_weaker!(stale, current)` <a id="method-c-refuse_weaker-21"></a> <a id="refuse_weaker!-class_method"></a>
- **`@raise`** [ArgumentError] when +current+ is less directly known than +stale+

### `relink(link, target)` <a id="method-c-relink"></a> <a id="relink-class_method"></a>
Links `link`'s node to the tag `target`, then soft-deletes `link`

### `relink_nodes(old_tag, target)` <a id="method-c-relink_nodes"></a> <a id="relink_nodes-class_method"></a>
Links every node tagged `old_tag` to `target`; returns links moved

### `remember_digest(htm, nodes, summary, confidence)` <a id="method-c-remember_digest"></a> <a id="remember_digest-class_method"></a>
Remembers `summary` through `htm` as an inferred digest of `nodes`, spanning
their event times; returns its id

### `remove_profile_entry(entity_id:, entry_id:)` <a id="method-c-remove_profile_entry"></a> <a id="remove_profile_entry-class_method"></a>
Removes an entry from an entity's profile (a soft delete)
- **`@param`** `entity_id` [Integer] the entity the profile is about
- **`@param`** `entry_id` [Integer] the entry to remove
- **`@raise`** [ArgumentError] for an unknown entity or an entry of another profile
- **`@return`** [Hash] :removed entry id and its :content as it was

### `renew_mentions(keep, sources)` <a id="method-c-renew_mentions"></a> <a id="renew_mentions-class_method"></a>
The mentions of a reworded node describe its old wording. With entity
extraction on they are deleted and the node is extracted again
(rewrite_content queues the job). With it off nothing would find them again,
so the node keeps those, its own and its `sources`', whose surface text the
new wording still has, located in it afresh.
- **`@return`** [Array<Class>] the job that extracts the node again; none with extraction off

### `retire_node(node, **link)` <a id="method-c-retire_node"></a> <a id="retire_node-class_method"></a>
Records the history link (see HTM::Models::NodeLink.link) and soft-deletes the
node it retires

### `retire_tag(old_tag, move)` <a id="method-c-retire_tag"></a> <a id="retire_tag-class_method"></a>
Relinks `old_tag`'s nodes to its new name and soft-deletes it; returns links
moved

### `reword(keep, content, content_hash, confidence:)` <a id="method-c-reword"></a> <a id="reword-class_method"></a>
Gives `keep` its new wording, inferred at `confidence`: the embedding of the
old wording goes, and so does the stamp saying entity extraction examined it
(HTM::EnrichmentStamp)

### `rewrite_content(keep, content, robot_id: nil, sources: [])` <a id="method-c-rewrite_content"></a> <a id="rewrite_content-class_method"></a>
New content means a new hash, embedding and tag set; the old wording survives
as a soft-deleted version node `keep` supersedes. The new wording is inferred
from the version and `sources`.

### `save_version(id)` <a id="method-c-save_version"></a> <a id="save_version-class_method"></a>
Copies node `id` as it stands into a soft-deleted node whose validity ends
now; returns the copy's id

### `shared_tags(nodes)` <a id="method-c-shared_tags"></a> <a id="shared_tags-class_method"></a>
Tag names every node carries

### `strict_supersede_node()` <a id="method-c-strict_supersede_node"></a> <a id="strict_supersede_node-class_method"></a>
Retires a node a newer one contradicts, as supersede_node does, unless the
newer node is less directly known: an inferred or hypothesis node may not
retire an asserted or extracted one (record a conflict instead). The
contradiction detector's robots supersede through this.
- **`@param`** `stale_id` [Integer] Node holding the outdated statement
- **`@param`** `current_id` [Integer] Node holding the current statement
- **`@param`** `reason` [String] Why the stale node is wrong now
- **`@param`** `transition` [String, Symbol, nil] removed, restored or changed
- **`@param`** `robot_id` [Integer, nil] Robot recording the change
- **`@raise`** [ArgumentError] as supersede_node does, and for a weaker node retiring a stronger one
- **`@return`** [Hash] :superseded and :by node ids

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
- **`@yield`** [Array(HTM::Models::Node, HTM::Models::Node)] optional guard, handed
[stale, current] inside the transaction before anything changes; it raises to refuse

### `validate_archive!(nodes, summary)` <a id="method-c-validate_archive-21"></a> <a id="validate_archive!-class_method"></a>
- **`@raise`** [ArgumentError] unless there are two nodes and a summary
