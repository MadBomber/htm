# ADR-018: Memory Timelines and Node Links

**Status**: Accepted

**Date**: 2026-12-04

**Decision Makers**: Dewayne VanHoozer

**Issue**: [#111](https://github.com/MadBomber/htm/issues/111)

---

## Context

HTM already retired memories in several places: the contradiction detector superseded nodes, the consolidator merged near-duplicates, and the archivist folded cold nodes into digests. Each one recorded the relationship in JSONB metadata (`supersedes`, `superseded_by`, `merged_into`, `archived_into`, `digest_of`), and propositions pointed at their source with `source_node_id`. That layout had problems:

- Nothing could ask "how did this fact change?" A history was scattered across metadata keys in both directions, with no index and no ordering.
- A caller could not record a change. `remember` had no way to say "this replaces that," so an update left both the old and new statements active.
- Content deduplication made some histories impossible. The unique `content_hash` index meant "has a cat → has no cat → has a cat" revived the first node and lost the middle state.
- A long-running session kept retired nodes in working memory, so the LLM was shown outdated statements as current.

## Decision

1. **A `node_links` table** (`from_node_id`, `to_node_id`, `kind`, `reason`, `transition`, `robot_id`, `created_at`). Its `kind` is one of `supersedes` (newer → older), `merged_into` (dropped → kept), `archived_into` (archived → digest) or `derived_from` (proposition → source). Foreign keys cascade, self-links are rejected, and `(from, to, kind)` is unique. Migration `00013` backfills it from the old metadata keys and removes them.
2. **Transitions**: `removed`, `restored` and `changed` describe what kind of change a supersede was.
3. **`remember(supersedes:, reason:, transition:)`** stores the new node and retires the old ones (soft delete, `valid_until` ended, link written) in one transaction. Only active nodes can be superseded.
4. **States are never revived across a history link.** `content_hash` is unique only among active nodes. Remembering text identical to a retired state creates a new node, while a plainly forgotten node is still revived. `restore` refuses when the content is active elsewhere.
5. **`HTM::Timeline`** walks the history links with a recursive CTE bounded by `max_depth` and returns the states and transitions ordered by time. `HTM#timeline` accepts a node id or a query; a query groups its matches into distinct histories.
6. **`recall(include_history: true)`** follows each result with the states it replaced, each with a `status` and a `history_note`. Working memory notes retired nodes the same way when it assembles context.
7. **Surfaces**:
   - CLI: `htm timeline`, `recall --history`, and `remember --supersedes/--reason/--transition`. `show` prints the status and links.
   - MCP: the `timeline` tool, `include_history` on `recall`, and `supersedes`/`reason`/`transition` on `remember`. `get_node` returns the status and links.

## Rationale

A link table makes history a first-class, indexed relation that can be walked in both directions without parsing JSON, and lets every writer (callers, robot teams, propositions) record changes in one shape. Keeping retired states as soft-deleted nodes reuses the existing soft-delete, restore and purge machinery, and keeps plain `recall` unchanged. The partial unique index is the smallest change that permits repeated states while still deduplicating live content.

## Consequences

### Positive

- "How did this change?" has an answer in the API, CLI and MCP.
- Updates retire the old fact atomically, so recall stops returning contradictory current facts.
- Provenance for propositions is a foreign key, so a purged source cleans up its links.

### Negative

- A history read costs a recursive query.
- Identical content can now exist more than once (one active row plus retired rows).

### Neutral

- Metadata keys that used to describe relationships are gone; backward compatibility is not a goal.

## Alternatives Considered

- **Keep metadata keys and add a GIN index**: still unordered and two-sided, and it offers nowhere to put a reason or a robot.
- **Version rows on one node (a `node_versions` table)**: this does not fit merges and archives, which join several nodes.
- **An edge type on `node_relationships`**: that table holds symmetric, weighted similarity edges that are rebuilt by a job, while history links are directed, permanent facts.

## References

- [Memory Timelines guide](../../../docs/guides/timeline.md)
- [ADR-017: Bitemporal Event Time](017-bitemporal-event-time.md)
