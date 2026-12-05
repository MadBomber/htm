# Timeframe Demo

This example demonstrates the timeframe options for filtering memories by time in HTM recall queries, and the event time that a timeframe filters on.

**Source:** [`examples/05_timeframe_demo.rb`](https://github.com/madbomber/htm/blob/main/examples/05_timeframe_demo.rb)

## Overview

Every memory carries two clocks: recorded time (`created_at`, when HTM stored it) and event time (`occurred_at` .. `occurred_until`, when it happened). A timeframe filters on event time by default. The example has two parts.

Part 1 shows every input `recall`'s `timeframe:` accepts and what `HTM::Timeframe.normalize` turns it into:

- No filter (`nil`)
- Date, DateTime and Time objects (the whole day)
- Range-based precise filtering
- Natural language expressions ("yesterday", "last week")
- Automatic timeframe extraction from queries (`:auto`)
- Multiple time windows

Part 2 stores six memories with event times and recalls them:

- Event time that is stated (`occurred_at:`), inferred from the text ("Yesterday ..."), or recorded (neither)
- Span overlap: an event spanning several days is found by a search for any day in it
- `time_axis: :recorded` to filter on when HTM stored the memory
- `as_of:` with `valid_from`/`valid_until` to recall what was true at a moment

## Running the Example

```bash
asgard examples timeframe_demo
# or
ruby examples/05_timeframe_demo.rb [--reset]
```

Part 2's memories carry `metadata: { demo: "05_timeframe_demo" }`, and each run deletes the previous run's. Enrichment runs inline, so LM Studio (or your configured provider) must be serving the embedding and tag models. The demo turns proposition extraction off so it stores only the memories it shows.

## Timeframe Options

### No Filter (nil)

```ruby
# Search all memories regardless of time
htm.recall("PostgreSQL", timeframe: nil)
```

### Date, DateTime or Time

Each is expanded to cover the entire day containing it:

```ruby
htm.recall("meetings", timeframe: Date.today)
htm.recall("events",   timeframe: DateTime.now)
htm.recall("logs",     timeframe: Time.now)
```

### Range (Precise Control)

```ruby
htm.recall("updates", timeframe: (Time.now - 7 * 86_400)..Time.now)
```

### Natural Language

HTM uses the Chronic gem for parsing natural language time expressions:

```ruby
htm.recall("notes", timeframe: "yesterday")
htm.recall("discussions", timeframe: "last week")
htm.recall("decisions", timeframe: "last month")
htm.recall("tasks", timeframe: "this morning")
```

#### Supported Expressions

| Expression | Meaning |
|------------|---------|
| `"yesterday"` | Previous day |
| `"last week"` | Previous calendar week (starting on `week_start`) |
| `"last month"` | Previous calendar month |
| `"today"` | Start of today until now |
| `"this morning"` | Today, 06:00 to noon |
| `"last 30 days"`, `"past 24 hours"`, `"past week"` | A window ending now (`"in the"` is optional) |
| `"few days ago"`, `"3 days ago"` | That whole day (3 days back) |
| `"an hour ago"`, `"2 weeks ago"`, `"a month ago"` | That clock hour, week (from `week_start`) or calendar month |
| `"2026-03-01"`, `"2026-03-01..2026-03-31"` | That day; an ISO8601 range |
| `"this weekend"` | The weekend in progress (Saturday 00:00 to Sunday 23:59:59); on a weekday, the one that just ended |
| `"last weekend"` | The latest weekend that has ended (on a Saturday or Sunday, the one before) |
| `"weekend before last"`, `"2 weekends ago"` | The weekend before that |

A string HTM does not recognize (`"all time"`) raises `HTM::ValidationError`; leave `timeframe` out to search all time.

### Automatic Extraction (`:auto`)

Extract the timeframe from the query text automatically:

```ruby
# The timeframe is extracted and removed from the search query
htm.recall("what did we discuss last week about databases", timeframe: :auto)
# Searches for: "what did we discuss about databases"
# Timeframe: last week's date range

htm.recall("show me notes from yesterday about PostgreSQL", timeframe: :auto)
# Searches for: "show me notes from about PostgreSQL"
# Timeframe: yesterday's date range

htm.recall("recent discussions about embeddings", timeframe: :auto)
# Searches for: "discussions about embeddings"
# Timeframe: the last 3 days
```

`HTM::Timeframe.normalize(:auto, query: ...)` returns the timeframe, the cleaned query and the extracted expression; the demo prints all three.

### Multiple Time Windows

Search across multiple date ranges (OR'd together):

```ruby
today = Date.today
days_since_friday = (today.wday + 2) % 7
days_since_friday = 7 if days_since_friday.zero?
last_friday = today - days_since_friday

htm.recall("standup notes", timeframe: [last_friday, last_friday - 7])
```

SQL equivalent on the event axis (a node's span overlaps any window):
```sql
WHERE (occurred_at <= w1_end AND COALESCE(occurred_until, occurred_at) >= w1_start)
   OR (occurred_at <= w2_end AND COALESCE(occurred_until, occurred_at) >= w2_start)
```

## Event Time

Part 2 stores these memories (all tagged with the demo's metadata mark):

```ruby
# stated: the caller says when it happened
htm.remember("Deployed version 2 of the billing service to production",
             occurred_at: TimeframeDemo.days_ago(45), metadata: mark)
# inferred: HTM reads "Yesterday" from the text
htm.remember("Yesterday the billing team rolled back the invoice cache change", metadata: mark)
# a span: an event with a start and an end
htm.remember("Billing team planning offsite in Denver",
             occurred_at: TimeframeDemo.days_ago(10), occurred_until: TimeframeDemo.days_ago(8),
             metadata: mark)
# recorded: no time stated or written, so it happened when it was stored
htm.remember("Bob joined the billing on-call rotation", metadata: mark)
# states with a validity window
htm.remember("Alice lived in Austin",
             valid_from: TimeframeDemo.days_ago(730), valid_until: TimeframeDemo.days_ago(180), metadata: mark)
htm.remember("Alice lives in Berlin", valid_from: TimeframeDemo.days_ago(180), metadata: mark)
```

It prints each node's `time_source`, recorded time, occurred span and validity window, then recalls them:

```ruby
# Event time (the default time_axis: :event): every memory was stored today,
# yet each timeframe finds it by when it happened
htm.recall("billing", timeframe: 60.days.ago..30.days.ago)   # the deploy
htm.recall("billing", timeframe: "yesterday")                # the rollback
htm.recall("what did billing do yesterday", timeframe: :auto)

# Spans overlap: the offsite ran from 10 to 8 days ago; the middle day finds it
htm.recall("billing", timeframe: Date.today - 9)

# Recorded time: reads created_at instead
htm.recall("billing", timeframe: 60.days.ago..30.days.ago, time_axis: :recorded)  # nothing
htm.recall("billing", timeframe: "today", time_axis: :recorded)                   # everything

# What was true then: valid_from (else occurred_at) at or before the moment,
# and valid_until unset or after it
htm.recall("Alice", as_of: 1.year.ago)     # Austin
htm.recall("Alice", as_of: Time.now)       # Berlin
htm.recall("Alice", as_of: "3 years ago")  # neither
```

(The `60.days.ago` style is the demo's shorthand in its printed output; the code computes those times with its `days_ago` helper.) The same filters are on the command line:

```bash
htm recall billing -t "last month" --time-axis recorded
htm recall Alice --as-of 2024-12-31
```

## Configuration

```ruby
HTM.configure do |config|
  # Configure week start for "last week" and weekend calculations
  config.week_start = :sunday  # or :monday
end
```

The demo prints `week_start` and `infer_event_time` (whether HTM reads times stated in the text; `HTM_EVENT_TIME__INFER`, default true).

## Summary Table

| Input Type | Behavior |
|------------|----------|
| `nil` | No time filter |
| `Date` | Entire day (00:00:00 to 23:59:59) |
| `DateTime` / `Time` | Entire day containing that moment |
| `Range` | Exact time window |
| `String` | Natural language parsing via Chronic |
| `:auto` | Extract from query, return cleaned query |
| `Array` | Multiple time windows OR'd together |

| `time_axis:` | Filters on |
|--------------|------------|
| `:event` (default) | `occurred_at .. occurred_until` overlaps the timeframe |
| `:recorded` | `created_at` falls in the timeframe |

| `time_source` | How `remember` set it |
|---------------|----------------------|
| `stated` | `remember(text, occurred_at: ..., occurred_until: ...)` |
| `inferred` | the text says it ("yesterday", "3 days ago", ...) |
| `recorded` | nothing better known: `occurred_at = created_at` |

## Special Keywords

| Keyword | Meaning |
|---------|---------|
| `few`, `a few`, `several` | Maps to 3 |
| `recently`, `recent` | Last 3 days |
| `weekend before last` | 2 weekends ago (Saturday 00:00 to Sunday 23:59:59) |
| `N weekends ago` | N weekends back, counting `last weekend` as 1 |

## See Also

- [Event Time Guide](../guides/event-time.md)
- [Recalling Memories Guide](../guides/recalling-memories.md)
- [Search Strategies Guide](../guides/search-strategies.md)
- [Timeframe API Reference](../api/yard/HTM/Timeframe.md)
