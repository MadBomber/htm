# ADR-017: Bitemporal Event Time for Memories

**Status**: Accepted

**Date**: 2026-12-04

**Decision Makers**: Dewayne VanHoozer

**Issue**: [#110](https://github.com/MadBomber/htm/issues/110)

---

## Context

HTM stamped every node with one time, `created_at`: when HTM stored it. Every timeframe search, relevance recency score and robot judgment ("which memory is newer?") read that column.

That conflates two clocks. A robot told in June that "we migrated to PostgreSQL 17 in March" stores a June memory about a March event. A search for what happened in March misses it, and a search for June finds it. Loaded documents were worse: a 2019 design note loaded today looked brand new. Derived memories (propositions, merged duplicates, archive digests) took the time they were created, not the time of the events they describe. And a superseded memory recorded only that it was replaced, not when the state it described stopped being true.

## Decision

Make `nodes` bitemporal.

- **Event time**: `occurred_at` (NOT NULL) and `occurred_until` (optional end of a span).
- **Validity**: `valid_from` and `valid_until` bound when a stated state was true.
- **Provenance**: `time_source` is one of `recorded`, `stated`, `inferred`, `derived`, `frontmatter` or `file`.
- `created_at` stays the recorded time.

The database guarantees the invariants: a trigger fills `occurred_at` from `created_at` when none is given (and keeps them together while the source is `recorded`), and CHECK constraints keep spans from ending before they start and `time_source` to its known values. Migration `00012` backfills `occurred_at` from `created_at`.

Where event time comes from:

1. An explicit `occurred_at` (API, CLI `--occurred-at`, MCP argument): `stated`.
2. A time the content states ("yesterday", "3 days ago", "March 3, 2025", "in 1969"), when `event_time.infer` is on: `inferred`. Only past times count, read relative to the recording time.
3. Otherwise `created_at`: `recorded`.

Derived memories inherit: propositions take their source's span and validity unless they state their own time; merges widen the kept node's span; digests span the archived nodes; supersession sets the stale node's `valid_until` to when its replacement became true; file chunks take frontmatter `date:` or the file's mtime.

Searches take an `HTM::SearchFilters` value (timeframe, metadata, time axis, as-of) instead of loose keywords:

- `time_axis: :event` (default) matches a node whose span overlaps the timeframe; `:recorded` reads `created_at`.
- `as_of:` keeps nodes whose validity covers that moment.
- Relevance recency ages a node by `occurred_at`.

## Rationale

- **Overlap, not containment.** A digest spanning a quarter must be found by a search for one week inside it.
- **Never-null `occurred_at`.** Every query can use one column with one index, with no `COALESCE(occurred_at, created_at)` everywhere.
- **Provenance column.** Inferred times can be wrong; recording where a time came from lets callers and robots weigh it, and lets file loading override only times nobody stated.
- **One filter object.** Adding the axis and as-of to every search signature (vector, fulltext, hybrid, relevance, tag search) as loose keywords would have spread four parameters through five call paths; `SearchFilters` carries them together and builds the SQL once.

## Consequences

### Positive

- Timeframe searches answer "what happened then", which is what users ask.
- Robots and relevance ranking judge age by the event, not the import date.
- Superseded states keep a queryable validity interval (`as_of`).

### Negative

- Inference is heuristic and can misread text; `event_time.infer: false` turns it off.
- Duplicate content reuses the existing node and keeps its event time, so a recurring event remembered twice keeps the first occurrence (#111 addresses recurring states).

### Neutral

- `time_axis: :recorded` restores the old behavior for any search.

## Alternatives Considered

- **Event time in metadata JSONB.** No type safety, no range index, no constraints.
- **Nullable `occurred_at` with a COALESCE at read time.** Every query and index would need the expression.
- **A separate events table.** Joins on every search for a one-to-one attribute.

## References

- `db/migrate/00012_add_event_time_to_nodes.rb`
- `lib/htm/event_time.rb`, `lib/htm/search_filters.rb`
- `docs/guides/event-time.md`
