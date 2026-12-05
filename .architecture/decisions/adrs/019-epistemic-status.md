# ADR-019: Epistemic Status, Evidence and Confidence

**Status**: Accepted

**Date**: 2026-12-04

**Decision Makers**: Dewayne VanHoozer

**Issue**: [#112](https://github.com/MadBomber/htm/issues/112)

---

## Context

HTM stored every memory the same way. A statement a user made, a fact a proposition job copied out of it, a digest the archivist wrote and a guess a robot made all looked alike to recall, to working memory and to the robot teams. That caused problems:

- An LLM reading the assembled context could not tell a stated fact from an inference, so it repeated guesses as facts.
- The contradiction detector could let an inferred memory retire a stated one.
- "When was this first mentioned?" had no honest answer. The earliest match could be an inference or a date read from text, and nothing said so.
- Propositions were marked with a metadata key (`is_proposition`), and digests and merge rewrites were not marked at all.

## Decision

1. **Two columns on `nodes`**: `epistemic_status` (`asserted`, `extracted`, `inferred` or `hypothesis`; not null, default `asserted`, indexed) and `confidence` (real, 0 to 1, nullable). Unrated memories count as fully confident in filters.
2. **Evidence is a link.** A memory links `derived_from` each memory it rests on. `node_links` gains `process` (what made the link: `caller`, `proposition_job`, `consolidator`, `archivist`, `contradiction_detector`) and `prior_status`, and two new kinds: `confirms` (evidence → confirmed node) and `contradicts` (an unresolved conflict).
3. **API**: `remember(status:, confidence:, evidence:)`, `recall(status:, min_confidence:)`, `confirm(node_id, evidence:, reason:, confidence:)` and `first_mention(topic)`. Raw recall rows carry `epistemic_status`, `confidence`, `evidence` and `conflicts`.
4. **Direct and indirect evidence.** `asserted` and `extracted` are direct; `inferred` and `hypothesis` are indirect, as is any memory whose date was read from its text. `first_mention` is `established` only when nothing indirect predates the earliest direct match, and otherwise lists the earlier indirect matches.
5. **Working memory labels** prefix each memory in the assembled context, for example `[stated 2026-02-01]` or `[inferred from #87, 2026-02-02, confidence 0.60]`.
6. **Writers set the status**: propositions and file chunks are `extracted`; consolidator rewrites and archivist digests are `inferred` with evidence links. The contradiction detector's supersede tool refuses a weaker memory retiring a direct one, and a new `record_conflict` tool records `contradicts` instead.
7. **Migration `00014`** backfills: `is_proposition` nodes and chunks become `extracted` (the metadata key is removed), digests and merge rewrites become `inferred`, and digests are linked to what they archived.
8. **Surfaces**:
   - CLI: `remember --status/--confidence/--evidence`, `recall --status/--min-confidence`, `htm confirm` and `htm first_mention`. `show` prints how the memory is known, its evidence and its conflicts.
   - MCP: the `confirm` and `first_mention` tools, `status`/`confidence`/`evidence` on `remember`, and `status`/`min_confidence` on `recall`. `get_node` returns the new fields.

## Rationale

A status column is cheap to filter and index, and its four values match the ways a memory actually enters HTM. Reusing `node_links` for evidence keeps provenance, history and conflicts in one directed, indexed relation that the timeline already knows how to read. A proposition is always `extracted`, even from an inferred source, because the evidence chain already carries the weakness and inheriting the status would break the proposition recursion guard. The input is named `status` everywhere, while output uses `epistemic_status` because `status` already means a timeline state (`current`, `superseded`, ...).

## Consequences

### Positive

- The LLM, robot teams and callers can see how each memory is known and what it rests on.
- First-mention questions say when they cannot be answered.
- Proposition identity is a column, not a metadata convention.

### Negative

- Working memory context is longer by one label per memory.
- Recall and labels each cost an extra query for evidence and conflicts.

### Neutral

- `metadata.is_proposition` is gone; backward compatibility is not a goal.
- `HTM#remember(supersedes:)` is not restricted by strength; only the robot tool is.

## Alternatives Considered

- **A confidence score alone**: it says how sure, not how the memory is known, and cannot tell an extracted fact from an inference.
- **Metadata keys**: unindexed and unvalidated, which is the problem `is_proposition` already had.
- **An evidence table**: duplicates `node_links`, which already has direction, reasons, robots and cascades.

## References

- [Epistemic Status guide](../../../docs/guides/epistemic-status.md)
- [ADR-018: Memory Timelines and Node Links](018-memory-timelines-and-node-links.md)
