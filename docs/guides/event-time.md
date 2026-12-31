# Event Time

Every memory carries two clocks:

- **Recorded time** (`created_at`): when HTM stored the memory.
- **Event time** (`occurred_at`, with an optional `occurred_until`): when the thing the memory describes happened.

They differ whenever a robot is told about the past. "We migrated to PostgreSQL 17 in March," remembered in June, happened in March. A timeframe search for March should find it, and a search for June should not.

A memory can also say how long a state held: `valid_from` and `valid_until` bound when a statement such as "Alice lives in Berlin" was true.

## Columns

| Column | Meaning |
|--------|---------|
| `occurred_at` | When the event happened. Never null: it defaults to `created_at` |
| `occurred_until` | When it stopped, for a span (a meeting, a quarter, a digest of many events) |
| `valid_from` | When the stated state became true (unset means from `occurred_at`) |
| `valid_until` | When the stated state stopped being true (unset means still true) |
| `time_source` | Where `occurred_at` came from (below) |

The database enforces that a span never ends before it starts.

### Time sources

| `time_source` | Set by |
|---------------|--------|
| `recorded` | Nothing better was known; `occurred_at` follows `created_at` |
| `stated` | The caller passed `occurred_at` |
| `inferred` | HTM read a time the content states ("yesterday", "3 days ago", "March 3, 2025", "in 1969") |
| `derived` | Taken from other memories: a proposition from its source, a merge or digest from the memories it covers |
| `frontmatter` | A loaded file's YAML `date:` |
| `file` | A loaded file's modification time |

## Remembering

```ruby
# Told when it happened
htm.remember("Deployed v2 to production", occurred_at: "2026-03-03")

# HTM reads the time from the text (event_time.infer, on by default)
htm.remember("Yesterday we rolled back the cache change")

# A span
htm.remember("Q1 planning offsite", occurred_at: "2026-01-12", occurred_until: "2026-01-14")

# A state with a known validity
htm.remember("Alice lives in Berlin", valid_from: "2025-06-01")
```

Times are a `Time`, a `Date`, an ISO8601 string, or natural language ("last Tuesday", "3 days ago"). Natural language is read as the past. Only past times are inferred from content: "we ship next week" stays `recorded`. "The last week of August 2023" is read as [recall reads it](recalling-memories.md#parts-of-a-named-period); when such a phrase has no clear dates ("the second week of March 2025"), content gets the start of the period it names (March 1), and an `occurred_at:` argument raises `ArgumentError`.

Remembering content that is already stored reuses the existing node and keeps its event time.

## Recalling

A `timeframe` filters on event time by default. A memory matches when its span, from `occurred_at` to `occurred_until` (or just `occurred_at`), overlaps the timeframe, so a digest covering January to March is found by a search for February.

```ruby
htm.recall("deploys", timeframe: "last month")                       # when it happened
htm.recall("deploys", timeframe: "last month", time_axis: :recorded) # when it was stored
```

`as_of` keeps only memories whose state was true at that moment: `valid_from` (or `occurred_at`) at or before it, and `valid_until` unset or after it.

```ruby
htm.recall("where does Alice live", as_of: "2024-12-31")
```

`now` says at which moment the question is asked. It moves the clock that relative phrases ("last week") are measured from, which `as_of` does not:

```ruby
htm.recall("what changed last week", timeframe: :auto, now: Time.utc(2026, 2, 18))
```

See [Asking as of Another Moment](recalling-memories.md#asking-as-of-another-moment).

Relevance ranking ages a memory by its event time, counted back from `now`, and timeframe-only searches order by it.

## Derived memories

| Memory | Event time |
|--------|------------|
| Proposition | A time it states, read relative to when its source was recorded; else its source's event time and validity |
| Merged memory (`consolidator`) | Widens to cover every merged memory: earliest start, latest end |
| Digest (`archivist`) | Spans the archived memories |
| Superseded memory (`contradiction_detector`) | Its `valid_until` is set to when the replacing memory became true |
| File chunk | The frontmatter `date:`, else the file's modification time, unless the chunk states its own time |

## Command line

```bash
htm remember "Deployed v2 to production" --occurred-at 2026-03-03
htm remember "Alice lives in Berlin" --valid-from 2025-06-01
htm recall deploys -t "last month"                       # event time
htm recall deploys -t "last month" --time-axis recorded  # recorded time
htm recall "Alice lives" --as-of 2024-12-31
htm show 42                                              # Occurred, Valid and Time source
```

## MCP

`remember` takes `occurred_at`, `occurred_until`, `valid_from` and `valid_until` (strings) and returns `occurred_at` and `time_source`. `recall` takes `time_axis` (`"event"` or `"recorded"`) and `as_of`, and each result includes `occurred_at` and `occurred_until`. `get_node` returns every event-time column.

## Configuration

```yaml
event_time:
  infer: true   # read times the content states; false leaves them as recorded
```

Environment variable: `HTM_EVENT_TIME__INFER`. Access: `HTM.config.infer_event_time`.

See [ADR-017](https://github.com/MadBomber/htm/blob/develop/.architecture/decisions/adrs/017-bitemporal-event-time.md) for the design.
