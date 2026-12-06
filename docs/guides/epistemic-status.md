# Epistemic Status

Not every memory is known the same way. "Alice said she moved to Berlin" was stated. "Alice probably lives in Berlin, she posts from there" was concluded. "Alice may be moving" is a guess. HTM records how each memory is known, what it rests on, and how confident its author was, so recall, working memory and robot teams can tell a fact from an inference.

## Statuses

| Status | Meaning | Printed as | Set by |
|--------|---------|------------|--------|
| `asserted` | Stated directly (the default) | `stated` | `remember`, `confirm` |
| `extracted` | Copied from a source without adding anything | `extracted` | propositions, file chunks |
| `inferred` | Concluded from other memories | `inferred` | callers, consolidator rewrites, archivist digests |
| `hypothesis` | A guess that has not been confirmed | `hypothesis` | callers |

`asserted` and `extracted` are **direct** evidence; `inferred` and `hypothesis` are **indirect**. A memory whose date was read from its own text (`time_source: 'inferred'`) is also treated as indirect when judging dates.

Each node has two columns:

- `epistemic_status`: one of the four statuses above (not null, default `asserted`).
- `confidence`: a number from 0 to 1, or null when unrated. Filters treat an unrated memory as fully confident.

Evidence is stored in `node_links`. The memory links `derived_from` each memory it rests on, and each link's `process` says what made it: `caller`, `proposition_job`, `consolidator`, `archivist` or `contradiction_detector`.

## Remembering with a status

```ruby
seen  = htm.remember("Alice posted a photo from Berlin", occurred_at: "2026-02-01")
guess = htm.remember("Alice lives in Berlin",
                     status: :inferred, confidence: 0.6, evidence: [seen])
```

`status` is validated, `confidence` must be between 0 and 1, and each `evidence` id must exist. The evidence links are written in the same transaction as the node.

## Recalling by status

```ruby
htm.recall("Alice", status: [:asserted, :extracted])     # direct evidence only
htm.recall("Alice", status: "inferred,hypothesis")       # what is uncertain
htm.recall("Alice", min_confidence: 0.8)                 # unrated counts as 1.0
htm.recall("Alice", raw: true).first
# => { "id" => 88, "content" => "...", "epistemic_status" => "inferred", "confidence" => 0.6,
#      "evidence" => [87], "conflicts" => [], ... }
```

Raw rows carry `epistemic_status`, `confidence`, `evidence` (the ids it rests on) and `conflicts` (the ids it was found to contradict).

## Working memory labels

`assemble_context` prefixes each memory with how it is known, so the LLM sees the difference:

```text
[stated 2026-02-01] Alice posted a photo from Berlin
[inferred from #87, 2026-02-02, confidence 0.60] Alice lives in Berlin
[extracted from notes.md, 2026-01-10] Alice works at Acme
[hypothesis ~2025-11-01] Alice may be moving
```

A `~` before the date means the date was read from the content rather than given.

## Confirming a memory

When evidence settles an inference or a hypothesis, confirm it:

```ruby
said = htm.remember("Alice told us she lives in Berlin now")
htm.confirm(guess, evidence: [said], reason: "Alice told us", confidence: 0.95)
# => { node_id: 88, epistemic_status: "asserted", prior_status: "inferred", confidence: 0.95, evidence: [91] }
```

The node becomes `asserted`. Each evidence node gets a `confirms` link to it that keeps the `prior_status` and the `reason`, so `htm show` and `get_node` explain the change.

## First mention

"When was this first mentioned?" is only answerable when the earliest evidence is direct. `first_mention` searches for the topic and judges the matches:

```ruby
htm.first_mention("Alice moved to Berlin")
# => { topic: "Alice moved to Berlin",
#      established: false,
#      earliest_direct: { node_id: 90, epistemic_status: "asserted", at: 2026-03-01, ... },
#      earlier_indirect: [{ node_id: 88, epistemic_status: "inferred", at: 2026-02-02, evidence: [87], ... }],
#      earliest_known: 2026-02-02,
#      matches: 3 }
```

The first mention is `established` only when there is direct evidence and nothing indirect points earlier. Otherwise `earlier_indirect` lists the matches that make it uncertain. It takes `strategy:` (default `:fulltext`), `limit:` (default 50) and `timeframe:`.

The answer also has `entity:`. When the whole topic is the name or an alias of exactly one known [entity](entities.md#timelines-and-first-mentions), no search is run: the matches are the earliest memories that mention the entity under any of its names, and `entity` is `{ id:, name:, type: }`. For any other topic it is `nil`.

## Robot teams

- **Contradiction detector**: it sees each memory's status and prefers asserted over inferred. Its `supersede_node` tool refuses to let an inferred or hypothesis memory retire a stated or extracted one. When neither side should win, it calls `record_conflict`, which links the two memories `contradicts` and leaves both active. Recall then lists each in the other's `conflicts`.
- **Consolidator**: a merge that rewrites content makes the result `inferred`, with the lowest confidence of the merged memories, and links it `derived_from` the earlier version and the dropped memories.
- **Archivist**: a digest is `inferred`, optionally rated with `confidence`, and linked `derived_from` every memory it archives.

`HTM#remember(supersedes:)` is not restricted: a caller that supersedes a stated memory with an inference is trusted to know why.

## Command line

```bash
htm remember "Alice lives in Berlin" --status inferred --confidence 0.6 --evidence 87
htm recall Alice --status asserted extracted --min-confidence 0.8
htm confirm 88 --evidence 91 --reason "Alice told us"
htm first_mention "Alice moved to Berlin"
htm show 88         # Known: stated 0.95; Evidence: #87; Links: ... #91 confirms #88
```

```text
$ htm first_mention Alice moved to Berlin
3 memories for "Alice moved to Berlin"
First mention NOT established.
  earliest direct:  2026-03-01 00:00  [90] stated  Alice moved to Berlin in March
  earlier indirect: 2026-02-02 00:00  [88] inferred 0.60 (from #87)  Alice lives in Berlin
  earliest known:   2026-02-02 00:00
```

Recall results show the status after the date, with `from:` and `conflicts with:` lines when there are any. Every command takes `--json`. When the query is an entity's name, `htm first_mention --json` has `entity`.

## MCP

- `remember` takes `status`, `confidence` and `evidence`, and returns them.
- `recall` takes `status` (a list) and `min_confidence`. Each result has `epistemic_status`, `confidence`, `evidence` and `conflicts`.
- `confirm` takes `node_id`, `evidence`, `reason` and `confidence`.
- `first_mention` takes `query`, `strategy`, `limit` and `timeframe`. Its answer has `entity`, which is null unless the query is the name of one known entity.
- `get_node` returns `epistemic_status`, `confidence`, `evidence` and `conflicts`. Its links include `process` and `prior_status`.

See the [MCP Server guide](https://madbomber.github.io/htm-cli/mcp/server/#confirm).

## Migration

Migration `00014` adds the columns and backfills them:

- Propositions (nodes marked `metadata.is_proposition`) and file chunks become `extracted`, and the `is_proposition` key is removed. Existing `derived_from` links get `process: 'proposition_job'`.
- Archive digests and memories rewritten by a merge become `inferred`. Each digest is linked `derived_from` the memories it archived.

## See also

- [Memory Timelines](timeline.md): how memories change and the `node_links` table
- [Event Time](event-time.md): `occurred_at` and `time_source`
- [Propositions](propositions.md): extracted facts
- [Robot Teams](robot-teams.md)
- ADR-019: Epistemic Status, Evidence and Confidence
