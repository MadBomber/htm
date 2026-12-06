# Memory Timelines

Facts change. Alice lived in Paris and now lives in Berlin. A cat runs away, then comes home. A rate limit goes from 1000 to 500 requests a minute. HTM keeps every state, records each change between them, and can tell you how a memory got to where it is.

## How history is stored

A state that is no longer true is **retired**: it is soft-deleted, its `valid_until` is set to when it stopped being true, and a row in `node_links` connects it to whatever replaced it. Retired states never show up in a plain `recall`. You only see them when you ask for history.

| Link kind | From → To | Written by |
|-----------|-----------|------------|
| `supersedes` | newer → older | `remember(supersedes:)`, the contradiction detector, and a merge that rewrites content |
| `merged_into` | dropped → kept | the consolidator |
| `archived_into` | archived → digest | the archivist |

Each link can carry a `reason` (why the change happened), a `transition` (the kind of change), and the `robot_id` that made it.

| Transition | Meaning |
|------------|---------|
| `removed` | Something stopped being true ("Alice has no cat") |
| `restored` | Something that was removed became true again ("the cat came home") |
| `changed` | A value changed ("moved from Paris to Berlin") |

`node_links` also holds `derived_from` (a proposition or inferred memory → what it rests on), `confirms` (evidence → the memory it confirmed), `contradicts` (two conflicting memories that were both kept) and `refers_to`. They record provenance and evidence, not history, so the timeline does not follow them; see [Epistemic Status](epistemic-status.md).

## Recording a change

Pass the ids of the memories the new one replaces:

```ruby
paris  = htm.remember("Alice lives in Paris", valid_from: "2025-01-01")
berlin = htm.remember("Alice lives in Berlin",
                      valid_from: "2026-03-03",
                      supersedes: paris, reason: "moved for work", transition: :changed)
```

Storing the new node and retiring the old one happen in one transaction, so a bad id leaves nothing behind. Only active nodes can be superseded.

Remembering text identical to a retired state creates a **new** node, so a sequence like "has a cat → has no cat → has a cat" keeps all three states. Remembering text identical to a plainly forgotten node (no history link) revives that node. `restore` refuses to bring back a node whose content is active again in another node.

## Reading history

### Timeline

`timeline` takes a node id (any state in the history, retired or not) or a query:

```ruby
htm.timeline(berlin)
# => [{ node_ids: [paris, berlin],
#       entries: [
#         { type: "state", node_id: paris, status: "superseded", content: "Alice lives in Paris", at: 2025-01-01, ... },
#         { type: "transition", kind: "supersedes", transition: "changed", node_id: berlin, replaces: paris,
#           reason: "moved for work", at: 2026-03-03, robot_id: 5 },
#         { type: "state", node_id: berlin, status: "current", content: "Alice lives in Berlin", at: 2026-03-03, ... }
#       ] }]

htm.timeline("where does Alice live", strategy: :hybrid, limit: 3)  # one history per distinct match
```

Entries are sorted by time. A state's time is its `valid_from`, else its `occurred_at`. A transition's time is when the older state stopped being valid, else when the link was recorded. A state's `status` is `current`, `superseded`, `merged`, `archived` or `deleted` (forgotten without a history link). The walk follows at most `max_depth` links (default 25), so a cycle cannot hang it.

### An entity's timeline

Give `entity:` instead of a subject to read everything memory knows about a person, organization, place, product or event in the order it happened:

```ruby
htm.timeline(entity: "Alice Chen")   # one history: her latest 200 memories and the states they replaced
```

The entity is named by its name, an alias or its id. `limit:` and `strategy:` do not apply, and a subject cannot be given as well. See [Named Entities](entities.md#timelines-and-first-mentions).

### Recall with history

```ruby
htm.recall("where does Alice live", include_history: true)
# => ["Alice lives in Berlin",
#     "(superseded by #41 on 2026-03-03, changed: moved for work) Alice lives in Paris"]
```

Each result is followed by the states it replaced, nearest first. Raw rows (`raw: true`) gain `status` and `history_note`. Earlier states do not join working memory, and the result can hold more than `limit` items.

### Working memory

If a node in working memory is retired, for example by a robot team while a session is running, `assemble_context` prefixes it with the same note. The LLM then sees that the statement is outdated instead of taking it as current.

## Command line

```bash
htm remember "Alice lives in Berlin" --supersedes 40 --reason "moved for work" --transition changed
htm timeline 41
htm timeline where does Alice live -s hybrid -l 3
htm timeline --entity "Alice Chen"      # an entity's history; --entity-type picks one when types share the name
htm recall "where does Alice live" --history
htm show 40          # Status: superseded; Links: #41 supersedes #40 (changed: moved for work)
```

```text
$ htm timeline 41
History 1 (2 states)
  2025-01-01 00:00  [40] superseded  Alice lives in Paris
  2026-03-03 00:00  -> #41 supersedes #40 (changed): moved for work
  2026-03-03 00:00  [41] current     Alice lives in Berlin
```

## MCP

- `remember` takes `supersedes`, `reason` and `transition`.
- `recall` takes `include_history`.
- `timeline` takes `query`, `node_id` or `entity`, plus `strategy`, `limit` and `max_depth` (`strategy` and `limit` do not apply to `entity`).
- `get_node` returns `status` and `links`.

See the [MCP Server guide](https://madbomber.github.io/htm-cli/mcp/server/#timeline).

## See also

- [Event Time](event-time.md): `valid_from` / `valid_until` and `as_of` searches
- [Robot Teams](robot-teams.md): the teams that merge, supersede and archive memories
- [Named Entities](entities.md): `timeline(entity:)`
- ADR-018: Memory Timelines and Node Links
