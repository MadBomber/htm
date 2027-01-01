# Recalling Memories from HTM

This guide covers HTM's powerful RAG-based retrieval system for finding relevant memories from your knowledge base.

## Basic Recall

The `recall` method searches long-term memory using topic and optional filters:

```ruby
memories = htm.recall(
  "database design",          # Topic (first positional argument)
  timeframe: "last week",     # Time range to search
  limit: 20,                  # Max results (default: 20)
  strategy: :vector,          # Search strategy (default: :fulltext)
  raw: true                   # Return full node hashes
)

memories.each do |memory|
  puts memory['content']
  puts "Similarity: #{memory['similarity']}"
  puts "Happened: #{memory['occurred_at']}"
  puts
end
```

Without `raw: true`, `recall` returns the content strings. Every memory found is also loaded into the robot's working memory.

<svg viewBox="0 0 900 700" xmlns="http://www.w3.org/2000/svg" style="background: transparent;">
  <!-- Title -->
  <text x="450" y="30" text-anchor="middle" fill="#E0E0E0" font-size="18" font-weight="bold">HTM RAG-Based Recall Process</text>

  <!-- Step 1: User Query -->
  <rect x="50" y="70" width="200" height="80" fill="rgba(76, 175, 80, 0.2)" stroke="#4CAF50" stroke-width="3" rx="5"/>
  <text x="150" y="95" text-anchor="middle" fill="#4CAF50" font-size="14" font-weight="bold">1. User Query</text>
  <text x="150" y="120" text-anchor="middle" fill="#B0B0B0" font-size="11">recall(</text>
  <text x="150" y="135" text-anchor="middle" fill="#B0B0B0" font-size="11">  "database design")</text>

  <!-- Arrow 1 to 2 -->
  <line x1="250" y1="110" x2="290" y2="110" stroke="#4CAF50" stroke-width="2" marker-end="url(#arrow-g)"/>

  <!-- Step 2: Generate Embedding -->
  <rect x="290" y="70" width="200" height="80" fill="rgba(33, 150, 243, 0.2)" stroke="#2196F3" stroke-width="2" rx="5"/>
  <text x="390" y="95" text-anchor="middle" fill="#2196F3" font-size="14" font-weight="bold">2. Generate Embedding</text>
  <text x="390" y="120" text-anchor="middle" fill="#B0B0B0" font-size="10">LLM Provider (RubyLLM)</text>
  <text x="390" y="135" text-anchor="middle" fill="#B0B0B0" font-size="10">[0.23, -0.57, ...]</text>

  <!-- Arrow 2 to 3 -->
  <line x1="490" y1="110" x2="530" y2="110" stroke="#2196F3" stroke-width="2" marker-end="url(#arrow-b)"/>

  <!-- Step 3: Database Search -->
  <rect x="530" y="70" width="200" height="80" fill="rgba(156, 39, 176, 0.2)" stroke="#9C27B0" stroke-width="2" rx="5"/>
  <text x="630" y="95" text-anchor="middle" fill="#9C27B0" font-size="14" font-weight="bold">3. Search Database</text>
  <text x="630" y="120" text-anchor="middle" fill="#B0B0B0" font-size="10">Vector + Event time</text>
  <text x="630" y="135" text-anchor="middle" fill="#B0B0B0" font-size="10">+ Full-text</text>

  <!-- Search Strategy Branches -->
  <line x1="630" y1="150" x2="200" y2="200" stroke="#2196F3" stroke-width="2" marker-end="url(#arrow-b2)"/>
  <line x1="630" y1="150" x2="450" y2="200" stroke="#4CAF50" stroke-width="2" marker-end="url(#arrow-g2)"/>
  <line x1="630" y1="150" x2="680" y2="200" stroke="#9C27B0" stroke-width="2" marker-end="url(#arrow-p)"/>

  <!-- Vector Search -->
  <rect x="100" y="210" width="200" height="120" fill="rgba(33, 150, 243, 0.15)" stroke="#2196F3" stroke-width="2" rx="3"/>
  <text x="200" y="235" text-anchor="middle" fill="#2196F3" font-size="12" font-weight="bold">Vector Search</text>
  <text x="120" y="260" fill="#B0B0B0" font-size="10">pgvector HNSW</text>
  <text x="120" y="280" fill="#B0B0B0" font-size="10">Cosine similarity</text>
  <text x="120" y="300" fill="#B0B0B0" font-size="10">Semantic matching</text>
  <text x="200" y="320" text-anchor="middle" fill="#4CAF50" font-size="9">~80ms</text>

  <!-- Full-text Search -->
  <rect x="350" y="210" width="200" height="120" fill="rgba(76, 175, 80, 0.15)" stroke="#4CAF50" stroke-width="2" rx="3"/>
  <text x="450" y="235" text-anchor="middle" fill="#4CAF50" font-size="12" font-weight="bold">Full-Text Search</text>
  <text x="370" y="260" fill="#B0B0B0" font-size="10">PostgreSQL GIN</text>
  <text x="370" y="280" fill="#B0B0B0" font-size="10">tsquery + pg_trgm</text>
  <text x="370" y="300" fill="#B0B0B0" font-size="10">Keyword matching</text>
  <text x="450" y="320" text-anchor="middle" fill="#4CAF50" font-size="9">~30ms</text>

  <!-- Hybrid Search -->
  <rect x="600" y="210" width="200" height="120" fill="rgba(156, 39, 176, 0.15)" stroke="#9C27B0" stroke-width="2" rx="3"/>
  <text x="700" y="235" text-anchor="middle" fill="#9C27B0" font-size="12" font-weight="bold">Hybrid Search</text>
  <text x="620" y="260" fill="#B0B0B0" font-size="10">Vector + text + tags</text>
  <text x="620" y="280" fill="#B0B0B0" font-size="10">RRF scoring</text>
  <text x="620" y="300" fill="#B0B0B0" font-size="10">Best results</text>
  <text x="700" y="320" text-anchor="middle" fill="#FFC107" font-size="9">~120ms</text>

  <!-- Results merge -->
  <line x1="200" y1="330" x2="450" y2="380" stroke="#2196F3" stroke-width="2"/>
  <line x1="450" y1="330" x2="450" y2="380" stroke="#4CAF50" stroke-width="2"/>
  <line x1="700" y1="330" x2="450" y2="380" stroke="#9C27B0" stroke-width="2"/>

  <!-- Step 4: Ranked Results -->
  <rect x="300" y="390" width="300" height="110" fill="rgba(255, 152, 0, 0.2)" stroke="#FF9800" stroke-width="2" rx="5"/>
  <text x="450" y="415" text-anchor="middle" fill="#FF9800" font-size="14" font-weight="bold">4. Ranked Results</text>
  <text x="320" y="440" fill="#B0B0B0" font-size="10">1. "PostgreSQL design" (0.92)</text>
  <text x="320" y="460" fill="#B0B0B0" font-size="10">2. "Database schema" (0.89)</text>
  <text x="320" y="480" fill="#B0B0B0" font-size="10">3. "Table relationships" (0.85)</text>

  <!-- Arrow 4 to 5 -->
  <line x1="450" y1="500" x2="450" y2="530" stroke="#FF9800" stroke-width="2" marker-end="url(#arrow-o)"/>

  <!-- Step 5: Load to Working Memory -->
  <rect x="300" y="540" width="300" height="110" fill="rgba(76, 175, 80, 0.2)" stroke="#4CAF50" stroke-width="2" rx="5"/>
  <text x="450" y="565" text-anchor="middle" fill="#4CAF50" font-size="14" font-weight="bold">5. Load to Working Memory</text>
  <text x="320" y="590" fill="#B0B0B0" font-size="10">• Add to in-memory cache</text>
  <text x="320" y="610" fill="#B0B0B0" font-size="10">• Fast LLM access</text>
  <text x="320" y="630" fill="#B0B0B0" font-size="10">• Return to user</text>

  <!-- Key Features -->
  <rect x="50" y="540" width="200" height="110" fill="rgba(33, 150, 243, 0.1)" stroke="#2196F3" stroke-width="1" rx="3"/>
  <text x="150" y="560" text-anchor="middle" fill="#2196F3" font-size="11" font-weight="bold">Key Features:</text>
  <text x="70" y="580" fill="#B0B0B0" font-size="9">✓ Temporal filtering</text>
  <text x="70" y="600" fill="#B0B0B0" font-size="9">✓ Semantic search</text>
  <text x="70" y="620" fill="#B0B0B0" font-size="9">✓ Keyword matching</text>
  <text x="70" y="640" fill="#B0B0B0" font-size="9">✓ Tag matching</text>

  <!-- Performance -->
  <rect x="650" y="540" width="200" height="110" fill="rgba(255, 193, 7, 0.1)" stroke="#FFC107" stroke-width="1" rx="3"/>
  <text x="750" y="560" text-anchor="middle" fill="#FFC107" font-size="11" font-weight="bold">Performance:</text>
  <text x="670" y="580" fill="#B0B0B0" font-size="9">Vector: ~80ms</text>
  <text x="670" y="600" fill="#B0B0B0" font-size="9">Full-text: ~30ms</text>
  <text x="670" y="620" fill="#B0B0B0" font-size="9">Hybrid: ~120ms</text>
  <text x="670" y="640" fill="#B0B0B0" font-size="9">✓ Optimized indexes</text>

  <defs>
    <marker id="arrow-g" markerWidth="10" markerHeight="10" refX="9" refY="3" orient="auto">
      <polygon points="0 0, 10 3, 0 6" fill="#4CAF50"/>
    </marker>
    <marker id="arrow-g2" markerWidth="10" markerHeight="10" refX="9" refY="3" orient="auto">
      <polygon points="0 0, 10 3, 0 6" fill="#4CAF50"/>
    </marker>
    <marker id="arrow-b" markerWidth="10" markerHeight="10" refX="9" refY="3" orient="auto">
      <polygon points="0 0, 10 3, 0 6" fill="#2196F3"/>
    </marker>
    <marker id="arrow-b2" markerWidth="10" markerHeight="10" refX="9" refY="3" orient="auto">
      <polygon points="0 0, 10 3, 0 6" fill="#2196F3"/>
    </marker>
    <marker id="arrow-p" markerWidth="10" markerHeight="10" refX="9" refY="3" orient="auto">
      <polygon points="0 0, 10 3, 0 6" fill="#9C27B0"/>
    </marker>
    <marker id="arrow-o" markerWidth="10" markerHeight="10" refX="9" refY="3" orient="auto">
      <polygon points="0 0, 10 3, 0 6" fill="#FF9800"/>
    </marker>
  </defs>
</svg>

## Understanding Timeframes

HTM supports both natural language timeframes and explicit ranges.

A timeframe filters on **event time**, when the memory happened (`occurred_at`, or the span to `occurred_until`), not when it was stored. Pass `time_axis: :recorded` to filter on `created_at` instead, and `as_of:` to keep only memories whose state was true at a moment:

```ruby
htm.recall("deploys", timeframe: "last month")                       # happened last month
htm.recall("deploys", timeframe: "last month", time_axis: :recorded) # stored last month
htm.recall("where does Alice live", as_of: "2024-12-31")             # true at the end of 2024
```

See [Event Time](event-time.md).

Superseded, merged and archived states are left out of results. Pass `include_history: true` to follow each result with the earlier states it replaced, each prefixed with a note such as `(superseded by #41 on 2026-03-03, changed: moved)`, or call `htm.timeline(id_or_query)` for the full history. See [Memory Timelines](timeline.md).

`status:` keeps only memories known certain ways (`status: [:asserted, :extracted]` keeps direct evidence), and `min_confidence:` drops less confident ones. Raw rows carry `epistemic_status`, `confidence`, `evidence` and `conflicts`. `htm.first_mention(topic)` says when something was first mentioned and whether memory can establish it. See [Epistemic Status](epistemic-status.md).

### Natural Language Timeframes

```ruby
# Today (midnight to now)
htm.recall("...", timeframe: "today")

# Yesterday
htm.recall("...", timeframe: "yesterday")

# Last calendar week / this week so far (week_start sets the first day)
htm.recall("...", timeframe: "last week")
htm.recall("...", timeframe: "this week")

# Last N units, ending now ("in the" is optional)
htm.recall("...", timeframe: "last 7 days")
htm.recall("...", timeframe: "in the past 30 days")
htm.recall("...", timeframe: "past 24 hours")

# The whole day, hour, week or month N units back
htm.recall("...", timeframe: "3 days ago")
htm.recall("...", timeframe: "a month ago")

# A date or an ISO8601 range (a date side covers its whole day)
htm.recall("...", timeframe: "2026-03-01")
htm.recall("...", timeframe: "2026-03-01..2026-03-31")

# This month / last month
htm.recall("...", timeframe: "this month")
htm.recall("...", timeframe: "last month")

# The last few (3) days
htm.recall("...", timeframe: "recently")
```

A string HTM does not recognize (for example `"all time"` or `"2026-02-30"`) raises `HTM::ValidationError`; to search all time, leave `timeframe` out. `HTM::Timeframe.normalize("...")` shows the range a phrasing produces.

### Parts of a Named Period

A part of a named month, quarter or year is read as that part:

| Phrase | Timeframe |
|---|---|
| "the last week of August 2023" | August 25 to 31: a week is seven days from the start or end of the period |
| "the last two weeks of August 2023", "the first 3 days of May" | that many days or weeks from the end or start |
| "the first weekend of August 2023" | Saturday August 5 and Sunday August 6 |
| "last Friday of March 2025", "the second Monday of May" | that day |
| "the first half of September", "the second half of 2025" | September 1 to 15; July to December. The halves of a 31-day month share the 16th |
| "the last quarter of 2025", "the first month of Q2 2025" | October to December; April |
| "the last week of last month", "the first week of this year" | counted from the current month, quarter or year |
| "since the last week of August 2023" | August 25, 2023 to now |

Without a year, it is the latest one that has begun: "the last week of August" asked in February is last year's.

Some phrases have no clear dates. HTM does not guess, because a wrong timeframe hides the memories you asked for. `:auto` leaves them in the query and sets no timeframe, and as a `timeframe:` string they raise `HTM::ValidationError`:

- "the second week of November": days 8 to 14, or the second week on the calendar
- a weekend that runs over the edge it is counted from: "the first weekend of October 2023", whose 1st is a Sunday
- "last week in August": last week, which was in August, or the last week of August ("the last week in August" and "last week in August 2023" are clear)
- "the last day of the month", "last week before January 23", "until the last week of May", or two such phrases in one query

"Last week", "last week of work" and other phrases that name no month, quarter or year keep their usual meaning.

### Extracting the Timeframe from the Query

With `timeframe: :auto`, HTM reads the time expression out of the topic and searches for the rest:

```ruby
htm.recall("what did we discuss last week about PostgreSQL", timeframe: :auto)
# timeframe: last week, query: "what did we discuss about PostgreSQL"
```

### Asking as of Another Moment

Relative phrases are measured from the current time. Pass `now:` to ask a question as if it were another moment: to replay a conversation, to test, or to look back at an incident.

```ruby
# On 2026-03-10, reviewing an incident of Wednesday 2026-02-18
htm.recall("what did we change in the deploy pipeline last week", timeframe: :auto, now: Time.utc(2026, 2, 18))
# timeframe: 2026-02-08 to 2026-02-14 (UTC), whatever today is

htm.recall("deploy pipeline", now: Time.utc(2026, 2, 18))
# no timeframe: everything up to 2026-02-18 00:00 UTC, nothing later
```

- Relative phrases, in `timeframe:` or found in the topic by `:auto`, are measured from `now` and read in its zone: "yesterday" at a UTC moment is the UTC day before. ISO8601 dates and Ruby times and ranges say which time they mean and are not affected.
- Without an explicit `timeframe:` (none, blank or `:auto`), memories from after `now` are left out: those whose `occurred_at` is later, or whose `created_at` is with `time_axis: :recorded`. An explicit timeframe decides alone.
- With `with_relevance: true`, a memory's age is counted back from `now`. A memory from after it counts as brand-new, as one from after the current time does without `now`.
- `now` takes a `Time`, `Date` (its first moment) or string, like `as_of`.

`now:` and `as_of:` are independent, and neither sets the other:

| Option | Question it answers | Effect |
|--------|---------------------|--------|
| `now:` | When is the question asked? | Moves the clock: phrases, ages, and the latest memory seen |
| `as_of:` | Which states were true then? | Keeps memories whose `valid_from`/`valid_until` hold that moment; phrases still count from `now` |

Give both to ask what was believed true at a past moment, in that moment's words. What memory has learned since still shows in other ways: a memory forgotten, superseded, merged or archived after `now` stays out of the results, and access counts, tags and entities are today's.

### Explicit Time Ranges

For precise control, use Ruby time ranges:

```ruby
# Specific date range
start_date = Time.new(2024, 1, 1)
end_date = Time.new(2024, 12, 31)
htm.recall(
  "annual report",
  timeframe: start_date..end_date
)

# Last 24 hours precisely
htm.recall(
  "errors",
  timeframe: (Time.now - 24*3600)..Time.now
)

# No time filter (all time)
htm.recall("architecture decisions")

# Relative to current time
three_days_ago = Time.now - (3 * 24 * 3600)
htm.recall(
  "bug fixes",
  timeframe: three_days_ago..Time.now
)

# A Date, Time or DateTime means that whole day
htm.recall("standup notes", timeframe: Date.new(2026, 3, 3))

# An Array means any of several windows
htm.recall("meetings", timeframe: [Date.new(2026, 3, 2), Date.new(2026, 3, 6)])
```

!!! tip "Choosing Timeframes"
    - Use **narrow timeframes** (days/weeks) for recent context
    - Use **wide timeframes** (months/years) for historical facts
    - **Leave out `timeframe:`** when searching unchanging facts or decisions

## Search Strategies

HTM provides three search strategies, each with different strengths.

### Vector Search (Semantic)

Vector search uses embeddings to find semantically similar memories.

```ruby
memories = htm.recall(
  "improving application performance",
  timeframe: "last month",
  strategy: :vector,
  limit: 10
)
```

**How it works**:

1. Converts your topic to a vector embedding via your configured provider (LM Studio, OpenAI, etc.)
2. Finds memories with similar embeddings using cosine similarity
3. Returns results ordered by semantic similarity

**Best for**:

- Conceptual searches ("how to optimize queries")
- Related topics ("database" finds "PostgreSQL", "SQL")
- Fuzzy matching ("ML" finds "machine learning")
- Understanding user intent

**Example**:

```ruby
# Will find memories about databases, even without the word "PostgreSQL"
memories = htm.recall(
  "data persistence strategies",
  timeframe: "last year",
  strategy: :vector
)

# Finds: "Use PostgreSQL", "Database indexing", "SQL optimization"
```

!!! note "Similarity Scores"
    Vector search returns a `similarity` score (0-1). Scores > 0.8 indicate high relevance, 0.6-0.8 moderate relevance, < 0.6 low relevance.

### Full-text Search (Keywords)

Full-text search uses PostgreSQL's text search for exact keyword matching.

```ruby
memories = htm.recall(
  "PostgreSQL indexing",
  timeframe: "last week",
  strategy: :fulltext,
  limit: 10
)
```

**How it works**:

1. Turns your query into stemmed terms with `plainto_tsquery('english', ...)`; a memory matches when its `tsvector` contains every term
2. Adds fuzzy matches from `pg_trgm` trigram similarity (at least 0.1) for typos and partial words, when the keyword matches do not fill `limit`. Memories of up to 2,000 characters are found through an index; longer ones are compared one by one
3. Returns results ranked by `rank`: keyword matches score `1.0 + ts_rank`, so they always come before trigram matches (scored by similarity); `match_type` says which kind each row is

**Best for**:

- Exact keyword matches ("PostgreSQL", "Redis")
- Technical terms ("JWT", "OAuth")
- Proper nouns ("Alice", "Project Phoenix")
- Acronyms ("API", "SQL", "REST")

**Example**:

```ruby
# Keyword matches need both "JWT" and "authentication" (stemmed)
memories = htm.recall(
  "JWT authentication",
  strategy: :fulltext
)

# Finds: "JWT authentication flow", "Implemented JWT auth for authenticated users"
# Misses: "Token-based login" (no keyword or close trigram match)
```

!!! note "Ranking Scores"
    Full-text search returns a `rank` score. Higher values indicate better keyword matches; values of 1.0 and above are keyword matches, values below 1.0 are trigram matches.

### Hybrid Search (Best of Both)

Hybrid search combines full-text and vector search for optimal results.

```ruby
memories = htm.recall(
  "database performance issues",
  timeframe: "last month",
  strategy: :hybrid,
  limit: 10
)
```

**How it works**:

1. Runs full-text, tag and vector searches, and an entity search when the query names a known entity, each over all memories (the query's tags are extracted by the tag LLM)
2. Ranks each result list on its own score
3. Merges the lists with Reciprocal Rank Fusion: a memory found by more than one search ranks above one found by a single search

Raw rows carry `rrf_score`, `similarity` (0.0 when the vector search did not find the row), `text_rank`, `matched_tags`, `tag_depth_score`, `entity_matches`, the per-search ranks `vector_rank`, `fulltext_rank`, `tag_rank` and `entity_rank`, and `sources` (which searches found it).

**Best for**:

- General-purpose searches (default recommendation)
- When you want both keyword matches and related concepts
- Balancing precision and recall
- Production applications

**Example**:

```ruby
# Combines keyword matching with semantic understanding
memories = htm.recall(
  "scaling our PostgreSQL database",
  timeframe: "this year",
  strategy: :hybrid
)

# Full-text: memories containing every keyword ("scaling", "PostgreSQL", "database"), or similar text
# Vector: memories semantically close to "scaling our database", keywords or not
# Fusion: memories in both lists rank highest
```

!!! tip "When to Use Hybrid"
    Hybrid is the recommended strategy for most queries. It provides good results across different query types without needing to choose between vector and full-text. (`recall` itself defaults to `:fulltext`, which needs no LLM call.)

## Search Strategy Comparison

| Strategy | Speed | Accuracy | Best Use Case |
|----------|-------|----------|---------------|
| Vector | Medium | High for concepts | Understanding intent, related topics |
| Full-text | Fast | High for keywords | Exact terms, proper nouns |
| Hybrid | Medium | Highest overall | General purpose, best default |

## Query Optimization Tips

### 1. Be Specific

```ruby
# Vague: Returns too many irrelevant results
htm.recall("data", timeframe: "last year")

# Specific: Returns targeted results
htm.recall("PostgreSQL query optimization", timeframe: "last year")
```

### 2. Use Appropriate Timeframes

```ruby
# Too wide: Includes outdated information
htm.recall("current project status", timeframe: "in the last 5 years")

# Right size: Recent context
htm.recall("current project status", timeframe: "last week")
```

### 3. Adjust Limit Based on Need

```ruby
# Few results: Quick overview
htm.recall("errors", timeframe: "last month", limit: 5)

# Many results: Comprehensive search
htm.recall("architecture decisions", timeframe: "last year", limit: 50)
```

### 4. Try Different Strategies

```ruby
# Start with hybrid (best all-around)
results = htm.recall("authentication", strategy: :hybrid)

# If too many results, try full-text (more precise)
results = htm.recall("JWT authentication", strategy: :fulltext)

# If no results, try vector (more flexible)
results = htm.recall("user validation methods", strategy: :vector)
```

## Filtering by Metadata

HTM supports metadata filtering directly in the `recall()` method. This is more efficient than post-filtering because the database does the work.

```ruby
# Filter by single metadata field
memories = htm.recall(
  "user settings",
  metadata: { category: "preference" }
)
# => Returns only nodes whose metadata has category "preference"

# Filter by multiple metadata fields
memories = htm.recall(
  "API configuration",
  metadata: { environment: "production", version: 2 }
)
# => Returns nodes with BOTH environment: "production" AND version: 2

# Combine with other filters
memories = htm.recall(
  "database changes",
  timeframe: "last month",
  strategy: :hybrid,
  metadata: { breaking_change: true },
  limit: 10
)
```

An Array means one of its values:

```ruby
htm.recall("amyloid", metadata: { journal: ["Cell Rep", "Pediatrics"], kind: "review" })
# => reviews from either journal
```

The keys are joined by "and". `HTM::MetadataMatch` among the values of a key joins another key by "or":

```ruby
# written by Chen, or reviewed by Chen; and of 2026 in both cases
htm.recall("amyloid", metadata: { author: ["Chen", HTM::MetadataMatch.of(reviewer: "Chen")], year: 2026 })
```

It takes several keys, which must then all match, and it belongs to the key it stands under: `facets` with `except: :metadata` leaves it out when it counts the values of that key.

- The node's metadata must match every key you specify
- The node's metadata can have additional fields (they're ignored)
- Types count: `year: 2024` does not match a stored `"2024"`
- A stored list matches when it holds the value: `authors: "Chen"` finds `authors: ["Chen", "Okafor"]`. For a list holding several values, nest them: `authors: [["Chen", "Okafor"]]`
- An empty Array is an error, as nothing could match it
- Nested objects work: `metadata: { user: { role: "admin" } }` matches `{ user: { role: "admin", name: "..." } }`

## Filtering by Tag

`tags:` keeps the memories that have a tag, or any tag under it:

```ruby
htm.recall("amyloid", tags: ["mesh:diseases"])                       # mesh:diseases:dementia counts
htm.recall("amyloid", tags: ["mesh:diseases", "topic:brain"])        # under either
htm.recall("amyloid", tags: ["mesh:diseases", "topic:brain"], tag_match: :all)
```

It works with every strategy. `query_tags:` is something else: it raises the relevance score of memories and leaves none out. When a [vocabulary](tags.md) puts a term in several places, a memory with that term is found under each of them.

## Recalling Without a Topic

With `nil` or a blank String as the topic, `recall` lists what the filters keep, latest first. Nothing is embedded and no model is asked. Without a filter a blank String, such as an empty search box, finds nothing, and `nil` raises `HTM::ValidationError`.

```ruby
htm.recall(nil, tags: ["mesh:diseases"], timeframe: "2024-01-01..2024-12-31")
htm.recall(nil, metadata: { journal: "Pediatrics" }, limit: 50)
```

## Paging

`offset:` skips results, so a list can be shown a page at a time:

```ruby
page  = 3
found = htm.recall("amyloid", tags: ["mesh:diseases"], limit: 20, offset: (page - 1) * 20, raw: true, observe: false)
total = htm.count("amyloid", tags: ["mesh:diseases"])
```

The order is the same on every page, and equal results are ordered by id, so no memory is on two pages or left out while nothing is stored or changed in between. `limit` is at most 1,000. What the pages add up to depends on the strategy:

| Strategy | Pages |
|----------|-------|
| no topic | Exactly what `count` counts, latest first |
| `:fulltext` | First what `count` counts, best first, then fuzzy matches (`match_type` `"trigram"`). Stop at the total to leave those out |
| `:vector` | All memories with an embedding, nearest first. There is no natural end: `count` counts those at least `min_similarity` close, and the pages go on below that. Very deep pages can come up short, as the index scan gives up after `hnsw.max_scan_tuples` rows |
| `:hybrid` | The candidates of the fused searches, at most 300 from each. After them pages are empty, even when `count` is higher |

For hybrid search keep `limit` the same on every page: the best `rerank.candidates` (or `limit`, if that is more) are reranked together, and the rest follow in fused order. A page can hold fewer than `limit` rows, because a proposition is folded into the memory it came from; the end is an empty page. Leave `:tags` out of `sources:`, since the tag model may read the topic differently for each page.

`offset:` cannot be combined with `with_relevance: true`, whose scores depend on the candidates compared.

## Filtering by Entity

When memories are linked to [named entities](entities.md), `recall` can keep only the ones that mention a person, organization, place, product or event, under any of its names:

```ruby
htm.recall("travel plans", entity: "Alice Chen")                # "Dr. Chen" counts when it is her alias
htm.recall("contracts", entities: ["Globex", "Acme Corp"])      # mentions either
htm.recall("contracts", entities: ["Globex", "Acme Corp"], entity_match: :all)
htm.recall("offsite", entity_type: :location)                   # mentions any location
```

An entity is given by name, alias, id or `HTM::Models::Entity`. An unknown entity matches nothing. The filters work with every strategy and combine with `timeframe`, `as_of`, `metadata`, `status` and `min_confidence`. Hybrid search also ranks memories higher when they mention entities the query names, with no filter given. On the command line the filters are `htm recall --entity NAME` (repeat it for several), `--entity-match any|all` and `--entity-type TYPE`; the MCP `recall` tool takes `entity`, `entities`, `entity_match` and `entity_type`. See [Named Entities](entities.md#recalling-by-entity).

## Filtering by Session or Namespace

`session:` limits a recall to the memories of one conversation, or of several. `namespace:` reads another namespace than the instance's own. See [Namespaces and Sessions](namespaces.md).

```ruby
htm.recall("the address", session: conversation.id)
htm.recall("refund policy", namespace: ["customer-42", "shared"])
```

## Filtering by Memory

`node_ids:` keeps a search to memories your application has already chosen, such as those of the documents that match another query. It works in `recall`, `count` and `facets`, with every strategy, and joins the other filters by "and":

```ruby
chosen = documents.flat_map(&:node_ids)
htm.recall("amyloid", strategy: :hybrid, node_ids: chosen, limit: 10)
htm.count("amyloid", node_ids: chosen)
```

This is not the same as leaving the others out of the result afterwards: by then they have taken places within `limit`.

- `nil` filters nothing. An empty list matches nothing, so a choice that came out empty does not open the search to everything.
- An id that is unknown, forgotten or in a namespace that is not read matches nothing.
- A list can hold up to 1,000,000 ids, and a long one takes time: in a collection of 10,360 memories a hybrid search took 0.13 s with 21,000 ids, 0.28 s with 100,000 and 1.9 s with a million.
- Propositions are memories with ids of their own. Name them too if they are to be found.
- `include_history: true` adds the earlier states of what was found, also when they are not in the list.
- The [recall log](#the-recall-log) keeps how many ids there were, not which.

## Counting and Narrowing

`recall` returns at most `limit` memories. `count` says how many match in all, and `facets` how they spread over tags, metadata values, entities and time. Together they let someone narrow a search step by step:

```ruby
htm.count("amyloid")   # => 159

htm.facets("amyloid",
           by: { tags: { under: "mesh", depth: 1 }, metadata: %w[journal kind], entities: { type: :gene }, time: :year })
# => { total: 159, total_is: :exact, capped: [],
#      tags: { "mesh:diseases" => 120, "mesh:chemicals" => 88 },
#      metadata: { "journal" => { "Cell Rep" => 12 }, "kind" => { "review" => 30, "trial" => 9 } },
#      entities: { "APP" => 70 },
#      time: { 2024 => 31, 2025 => 44 } }
```

Each count is the total of the same search narrowed to that value: after choosing `metadata: { kind: "review" }` the total is 30. Another entity type or period takes the place of the one filtered by, so with an `entity_type:` or `timeframe:` filter only the values within it are counted. An entity named in a filter is looked up among the types filtered by, so with `entity: "Alice Chen"` the `entity_type` facet lists only the types that have an Alice Chen; give her id to count every type mentioned beside her. Without a topic both count what the filters keep, and without filters the whole namespace.

Once a value is chosen, the others in its list would drop to zero or near it. `except:` counts a facet as if its own filter were off, so its other values can still be offered:

```ruby
htm.facets("amyloid", metadata: { kind: "review" }, by: { metadata: %w[journal kind] }, except: :metadata)
# "kind" still counts trials; "journal" counts reviews only
```

What matches depends on the strategy. **`count` can be lower than the number of rows `recall` can show**, because `recall` also lists memories that are merely similar:

| Strategy | Counted |
|----------|---------|
| `:fulltext` (default) | Memories holding all the words of the topic. `recall` may list fuzzy matches (`match_type` `"trigram"`) after them, which are **not counted** |
| `:vector` | Memories at least `min_similarity` close to the topic (0.7 by default), up to 1,000. `recall` also lists memories below that similarity, which are **not counted** |
| `:hybrid` | Either of those, or a mention of an entity the topic names. Tags and relationships only rank, so what `recall` finds by those alone is **not counted**, nor are its fuzzy matches and more distant memories |

`total_is: :capped` says that the vector search left close memories out, so the total is a minimum; `capped:` names the facets whose counts are minimums. They can differ, as a facet in `except:` is counted over more memories.

`time:` counts on the clock Ruby runs in, which is also how `timeframe: "2024-01-01..2024-12-31"` is read. With another `zone:` a memory near midnight can count in another year than that timeframe finds it in.

`ids: true` adds the ids of the matches, latest first, up to 1,000. `count` and `facets` never write anything, and the tag model never reads the topic.

To show results without recording that they were recalled, pass `observe: false` to `recall`. To keep a hybrid recall from asking a model about the topic, choose its searches:

```ruby
htm.recall("amyloid", strategy: :hybrid, sources: [:fulltext, :vector, :entities], observe: false)   # one embedding, no tag extraction
htm.recall("amyloid", strategy: :hybrid, sources: [:fulltext, :entities], observe: false)            # no model at all
```

### Giving a vector you already have

`recall`, `count` and `facets` embed the topic when they search by meaning. With `embedding_service:` something of yours does it, for example a store of the vectors of earlier questions:

```ruby
class QuestionVectors
  def initialize = @kept = {}

  def embed_query(topic) = @kept[topic] ||= HTM.embed_query(topic)
end

vectors = QuestionVectors.new
htm.recall("amyloid", strategy: :vector, embedding_service: vectors)
htm.facets("amyloid", strategy: :vector, by: { time: :year }, embedding_service: vectors)   # asks no model
```

The vector must come from the configured embedding model, with its query prefix, as `HTM.embed_query` makes it. Results are cached by the topic and the configured model, not by the service.

## Documents Stored in Pieces

An application may store one document as several memories, each with the same `document_id` (or any other top-level key) in its metadata. `distinct:` makes `recall`, `count` and `facets` speak of documents instead of memories:

```ruby
matching = { tags: ["mesh:diseases"], distinct: "document_id" }

htm.count("amyloid", **matching)                                            # => 41 documents
htm.recall("amyloid", limit: 25, offset: 25, raw: true, **matching)         # the second 25, each as its best passage
htm.facets("amyloid", by: { metadata: "journal" }, ids: true, **matching)
# => { total: 41, total_is: :exact, capped: [], ids: ["doc-12", "doc-7", ...], metadata: { "journal" => { "Cell Rep" => 6 } } }
```

- **A document matches when one of its memories does**, by itself: that memory passes every filter and holds all the words. A tag on one piece and a word in another do not add up to a match.
- **`recall` returns one memory per document**, the best matching one (without a topic, the latest), so `limit` and `offset` count documents. No document is on two pages. What the pages add up to is in the table under [Paging](#paging), read with documents for memories. Hybrid search looks at up to 1,200 memories from each search instead of 300, and its pages end with the documents those belong to.
- **`count` and every facet count are numbers of documents.** Each is still the total after choosing that value. One document can count for several values, when its memories differ.
- **`ids: true` gives the values of the key** instead of memory ids, best match first, up to 1,000. The order is that of `recall`. With `:hybrid` it can differ, because all matches are ranked, not only the candidates, and nothing is reranked; and with `:vector` where the index is approximate.
- **Memories without the key are left out**, as are those with `null` for it. `distinct:` is therefore a filter, and a `recall` without a topic needs no other.
- A value is compared as a whole and with its type: `7` and `"7"` are two documents, and so are two different lists.
- **When several namespaces are read, the key must be unique across them.** `namespace: ["a", "b"]` takes the same value in both for one document, in counts and pages alike. If two namespaces can use the same value, put the namespace into it.
- `include_history: true` cannot be combined with `distinct:` and raises `HTM::ValidationError`: the earlier states would come on top of `limit` and repeat a document.

[Propositions](propositions.md#propositions-and-metadata) do not take over their source's metadata, so they belong to no document and are left out too.

## Combining Search with Filters

While `recall` handles timeframes, topics, metadata, epistemic status and confidence in the database, you can filter the raw rows further. Raw rows carry `id`, `content`, `access_count`, `restated_count`, `created_at`, `occurred_at`, `token_count`, the strategy's scores, and `epistemic_status`, `confidence`, `evidence` and `conflicts`; they do not include `metadata` (filter on it with `metadata:`). All robots share one memory, so rows have no robot field.

```ruby
# Recall memories with full data
memories = htm.recall(
  "database",
  timeframe: "last month",
  strategy: :hybrid,
  limit: 50,
  metadata: { priority: "high" },  # Filter by metadata in the query
  raw: true                        # Get full node hashes
)

# Filter by when it happened (Time values)
recent = memories.select { |m| m['occurred_at'] > Time.now - 7*24*3600 }

# Keep memories found by more than one hybrid search
corroborated = memories.select { |m| m['sources'].size > 1 }

# Leave out memories something newer contradicts
uncontested = memories.select { |m| m['conflicts'].empty? }
```

## Relevance Scoring

`with_relevance: true` adds a `relevance` score (0 to 10) and the node's `tags` to each row and orders by it. The score weighs semantic similarity, tag overlap with `query_tags:`, recency (counted back from `now:`, by default the current time), access frequency and how often the memory was stated (weights under `relevance:` in the [configuration](configuration.md)). Candidates come from vector search for `strategy: :vector` or `:hybrid`, from full-text search otherwise.

```ruby
htm.recall(
  "connection pooling",
  strategy: :vector,
  with_relevance: true,
  query_tags: ["database:postgresql"],
  raw: true
).each { |m| puts "#{m['relevance'].round(2)} #{m['content']}" }
```

## Explaining Results

`explain: true` shows why each memory was returned: which searches found it, where each ranked it and on what score. It returns full node hashes, as `raw: true` does, each with an `'explain'` hash.

```ruby
memories = htm.recall("pgvector index limits", strategy: :hybrid, explain: true)

memories.first['explain']
# => {
#   "strategy"    => "hybrid",
#   "searches"    => {
#     "fulltext" => { "rank" => 1,  "score" => 1.2683, "score_name" => "text_rank",  "rrf_term" => 0.016393 },
#     "vector"   => { "rank" => 10, "score" => 0.0398, "score_name" => "similarity", "rrf_term" => 0.014286 }
#   },
#   "rrf_score"   => 0.030679,
#   "adjustments" => [{ "stage" => "rerank", "score" => 0.9764 }]
# }
```

| Key | Meaning |
|-----|---------|
| `strategy` | The search that ran: `hybrid`, `vector` or `fulltext`; `recent` for a recall without a topic, which has no `searches` |
| `searches` | One entry for each search that found the memory. A search that did not find it has no entry |
| `searches[name]['rank']` | The memory's rank in that search, 1 being the best |
| `searches[name]['score']`, `['score_name']` | The raw score that search ranked it on, and what the score is: `text_rank` (full-text), `similarity` (vector), `tag_match_count` (tags, with the tags under `matched_tags`), `entity_matches` (entities: how many of the entities the query names the memory mentions. With `entity.rarity_weighting` on, the default, `rank` follows the summed [rarity weight](entities.md) of those entities, which the search does not return, so a memory with fewer matches can outrank one with more) |
| `searches[name]['rrf_term']` | Hybrid only: what the search added to the RRF score, `1 / (60 + rank)` |
| `rrf_score` | Hybrid only: the fused score, the sum of the `rrf_term`s. `nil` for `:vector` and `:fulltext` |
| `adjustments` | Stages that scored the memory again after the search, in the order they ran, each `{ "stage" => name, "score" => value }`. Hybrid search lists `rerank`, which [settles near-ties](search-strategies.md#reranking), unless it is turned off. Empty when no such stage ran |

A memory found by one search only has one entry, so a missing entry answers "why was this not ranked higher":

```ruby
memories.each do |m|
  found_by = m['explain']['searches'].map { |name, search| "#{name} ##{search['rank']}" }
  puts "#{m['id']}: #{found_by.join(', ')}"
end
# 1905: fulltext #1, vector #10
# 1904: vector #45            <- never says "pgvector", so full-text search missed it
```

`:vector` and `:fulltext` give the same hash with their one search and no RRF score:

```ruby
htm.recall("pgvector index limits", strategy: :vector, explain: true).first['explain']
# => { "strategy" => "vector", "rrf_score" => nil, "adjustments" => [],
#      "searches" => { "vector" => { "rank" => 1, "score" => 0.83, "score_name" => "similarity" } } }
```

With `with_relevance: true` the search entry holds the rank and raw score of the candidate search, and the relevance score that reordered the results is the adjustment:

```ruby
htm.recall("pgvector index limits", with_relevance: true, explain: true).first['explain']['adjustments']
# => [{ "stage" => "relevance", "score" => 5.11 }]
```

Without `explain` the results are exactly what they were, and no extra work is done: the explanation is built from columns the search already returns, so it costs no query. Hybrid results are ordered by the [rerank](search-strategies.md#reranking) score; `rerank: false` orders them by `rrf_score`. Earlier states added by `include_history: true` were not found by the search and have no `explain`. `HTM::NodeView.recall_entries` carries the hash through as `explain:`.

## The Recall Log

The recall log records which query returned which memories, so that "why did the robot say that?" can be answered afterwards. It is off by default.

```ruby
HTM.configure { |config| config.recall_log.enabled = true }   # or HTM_RECALL_LOG__ENABLED=true

htm.recall("pgvector index limits", strategy: :hybrid, timeframe: "last month")

HTM::RecallLog.recent(limit: 5)   # the latest recalls, newest first
# => [{ id: 97, query: "pgvector index limits", strategy: "hybrid",
#       filters: { "timeframe" => "last month" }, robot_id: 3, robot: "Code Helper",
#       results: [{ "id" => 1905, "score" => 0.0307 }, { "id" => 1904, "score" => 0.0095 }],
#       node_ids: [1905, 1904], result_count: 2, created_at: 2026-12-15 11:15:29 -0600 }]

HTM::RecallLog.for_node(1905)     # the recalls that returned node 1905, with its rank and score in each
# => [{ id: 97, query: "pgvector index limits", ..., rank: 1, score: 0.0307 }]
```

Each `recall` writes one row to the `recall_logs` table: the query, the strategy, the options that were set (`filters`), the robot, and the ids of the returned memories with their scores. **No memory content is copied.** The query text is stored as given.

- With the setting off, `recall` makes no write and no extra query.
- A log write that fails is logged as a warning (`Recall log not written: ...`) and the recall still returns its results.
- `HTM::RecallLog.recent(robot_id: htm.robot_id)` lists one robot's recalls. `HTM::NodeView.recall_log_entries` gives the entries with ISO8601 times.
- A row keeps the id of a memory that was later deleted for good.

**Retention.** Two limits keep the table small; both apply, and `0` turns one off:

| Setting | Default | Meaning |
|---------|---------|---------|
| `recall_log.max_rows` | `10000` | Newest rows kept |
| `recall_log.max_age_days` | `90` | Days a row is kept |
| `recall_log.prune_every` | `100` | Logged recalls between two prunings (`0`: never prune automatically) |

Pruning runs once every `prune_every` logged recalls and deletes through the primary key and the `created_at` index, so most recalls only insert one row. `HTM::RecallLog.prune!` applies the limits at once.

## Advanced Query Patterns

### Pattern 1: Multi-Topic Search

Search for multiple related topics:

```ruby
def search_multiple_topics(htm, timeframe, topics, strategy: :hybrid, limit: 10)
  results = []

  topics.each do |topic|
    results.concat(
      htm.recall(
        topic,
        timeframe: timeframe,
        strategy: strategy,
        limit: limit,
        raw: true
      )
    )
  end

  # Remove duplicates by id
  results.uniq { |m| m['id'] }
end

# Usage
memories = search_multiple_topics(
  htm,
  "last month",
  ["database optimization", "query performance", "indexing strategies"]
)
```

### Pattern 2: Iterative Refinement

Start broad, then narrow:

```ruby
# First pass: Broad search
broad_results = htm.recall(
  "architecture",
  timeframe: "last year",
  strategy: :vector,
  limit: 100,
  raw: true
)

# Analyze results, refine query
relevant_terms = broad_results
  .select { |m| m['similarity'].to_f > 0.7 }
  .map { |m| m['content'].split.first(3).join(' ') }
  .uniq

# Second pass: Refined search
refined_results = htm.recall(
  "architecture #{relevant_terms.first}",
  timeframe: "last year",
  strategy: :hybrid,
  limit: 20
)
```

### Pattern 3: Threshold Filtering

Only keep high-quality matches:

```ruby
def recall_with_threshold(htm, topic, timeframe: nil, threshold: 0.7, strategy: :vector)
  results = htm.recall(
    topic,
    timeframe: timeframe,
    strategy: strategy,
    limit: 50,  # Get more candidates
    raw: true
  )

  # Filter by similarity threshold
  case strategy
  when :vector, :hybrid
    results.select { |m| m['similarity'].to_f >= threshold }
  when :fulltext
    # For fulltext, use rank threshold (adjust as needed)
    results.select { |m| m['rank'].to_f >= threshold }
  end
end

# Usage
high_quality = recall_with_threshold(
  htm,
  "performance optimization",
  timeframe: "last month",
  threshold: 0.8
)
```

### Pattern 4: Time-Weighted Search

Weight results by recency:

```ruby
def recall_time_weighted(htm, topic, timeframe: nil, recency_weight: 0.3)
  memories = htm.recall(
    topic,
    timeframe: timeframe,
    strategy: :hybrid,
    limit: 50,
    raw: true
  )

  # Calculate time-weighted score
  now = Time.now
  memories.each do |m|
    age_days = (now - m['occurred_at']) / (24 * 3600)

    # Decay factor: newer is better
    recency_score = Math.exp(-age_days / 30.0)  # 0.37 after 30 days

    # Combine similarity and recency
    similarity = m['similarity'].to_f
    m['weighted_score'] = (
      similarity * (1 - recency_weight) +
      recency_score * recency_weight
    )
  end

  # Sort by weighted score
  memories.sort_by { |m| -m['weighted_score'] }
end
```

### Pattern 5: Context-Aware Search

Include current context in search:

```ruby
class ContextualRecall
  def initialize(htm)
    @htm = htm
    @current_context = []
  end

  def add_context(key, value)
    @current_context << { key: key, value: value }
  end

  def recall(topic, timeframe: nil, strategy: :hybrid)
    # Enhance topic with current context
    context_terms = @current_context.map { |c| c[:value] }.join(" ")
    enhanced_topic = "#{topic} #{context_terms}"

    @htm.recall(
      enhanced_topic,
      timeframe: timeframe,
      strategy: strategy,
      limit: 20
    )
  end
end

# Usage
recall = ContextualRecall.new(htm)
recall.add_context("project", "e-commerce platform")
recall.add_context("focus", "checkout flow")

# Search includes context automatically
results = recall.recall(
  "payment processing",
  timeframe: "last month"
)
```

## Looking Up Specific Memories

For known node IDs, access the node directly via the model:

```ruby
# Look up by node ID
node = HTM::Models::Node.first(id: node_id)

if node
  puts node.content
  puts "Tags: #{node.tag_names.join(', ')}"
  puts "Created: #{node.created_at}"
else
  puts "Memory not found"
end
```

!!! note
    Direct model access is faster than `recall` because it doesn't require embedding generation or similarity calculation.

## Working with Search Results

### Result Structure

When using `raw: true`, each memory returned by `recall` has these fields:

```ruby
memory = {
  'id' => 123,                              # Database ID
  'content' => "Decision text...",          # The memory content
  'access_count' => 4,                      # Times recalled
  'restated_count' => 2,                    # Times stated
  'created_at' => 2026-01-15 10:30:00 UTC,  # When HTM stored it (Time)
  'occurred_at' => 2026-01-14 09:00:00 UTC, # When it happened (Time)
  'token_count' => 150,                     # Token count
  'epistemic_status' => 'asserted',         # How it is known
  'confidence' => nil,                      # 0.0-1.0, nil when unrated
  'evidence' => [],                         # Nodes it rests on
  'conflicts' => [],                        # Nodes that contradict it
  # Strategy scores:
  'similarity' => 0.85                      # :vector
  # 'rank', 'match_type'                    # :fulltext
  # 'rrf_score', 'similarity', 'text_rank', 'matched_tags', 'sources', ...  # :hybrid
}
```

With `include_history: true`, earlier states also carry a `history_note`. With `explain: true`, each memory also carries an `explain` hash (see [Explaining Results](#explaining-results)).

When using `raw: false` (default), `recall` returns just the content strings:

```ruby
memories = htm.recall("database")
# => ["PostgreSQL is great...", "Use connection pooling...", ...]
```

### Processing Results

```ruby
memories = htm.recall("errors", timeframe: "last month", strategy: :vector, raw: true)

# Sort by similarity
by_similarity = memories.sort_by { |m| -m['similarity'].to_f }

# Group by how each memory is known
by_status = memories.group_by { |m| m['epistemic_status'] }

# Extract just the content
content = memories.map { |m| m['content'] }

# Create summary
summary = memories.map do |m|
  "#{m['content'][0..100]}... (sim: #{m['similarity']})"
end.join("\n\n")
```

## Common Use Cases

### Use Case 1: Error Analysis

Find recent errors and their solutions:

```ruby
# Find recent errors
errors = htm.recall(
  "error exception failure",
  timeframe: "in the last 7 days",
  strategy: :fulltext,
  limit: 20,
  raw: true
)

# Group by error pattern
error_types = errors
  .map { |e| e['content'][/Error: (.+?)$/, 1] }
  .compact
  .tally

puts "Error frequency:"
error_types.sort_by { |_, count| -count }.each do |type, count|
  puts "  #{type}: #{count} occurrences"
end
```

### Use Case 2: Decision History

Track decision evolution:

```ruby
# Get all decisions about a topic (filter by metadata)
decisions = htm.recall(
  "authentication",
  strategy: :hybrid,
  limit: 50,
  metadata: { category: "decision" },
  raw: true
)

# Sort chronologically by when each decision happened
timeline = decisions.sort_by { |d| d['occurred_at'] }

puts "Decision timeline:"
timeline.each do |decision|
  puts "#{decision['occurred_at']}: #{decision['content'][0..100]}..."
end
```

For how one memory changed over time (superseded, merged or archived states), use `htm.timeline(id_or_query)`; see [Memory Timelines](timeline.md).

### Use Case 3: Knowledge Aggregation

Gather all knowledge about a topic:

```ruby
def gather_knowledge(htm, topic)
  # One metadata-filtered recall per category
  %w[fact decision code].to_h do |category|
    [category, htm.recall(topic, strategy: :hybrid, limit: 100, metadata: { category: category })]
  end
end

knowledge = gather_knowledge(htm, "PostgreSQL")
```

### Use Case 4: Conversation Context

Recall recent conversation:

```ruby
def get_conversation_context(htm, topic, session_id, turns: 5)
  # Recent turns remembered with metadata: { session_id: ... }
  htm.recall(
    topic,
    timeframe: "in the last 24 hours",
    time_axis: :recorded,              # when the turns were stored
    metadata: { session_id: session_id },
    limit: turns * 2,                  # user + assistant messages
    raw: true
  ).sort_by { |m| m['created_at'] }
   .last(turns * 2)
end
```

## Performance Considerations

### Search Speed

- **Full-text**: Fastest (~50-100ms)
- **Vector**: Medium (~100-300ms)
- **Hybrid**: Medium (~150-350ms)

Times vary based on database size and query complexity.

### Optimizing Queries

```ruby
# Slow: Wide timeframe + high limit
htm.recall("...", timeframe: "in the last 5 years", limit: 1000)

# Fast: Narrow timeframe + reasonable limit
htm.recall("...", timeframe: "last week", limit: 20)
```

### Caching Results

Long-term memory already caches search results: `HTM.new(db_cache_size: 1000, db_cache_ttl: 300)` are the defaults (`db_cache_size: 0` turns the cache off), and forgetting or restoring a memory clears it. For an application-level cache of whole `recall` calls:

```ruby
class CachedRecall
  def initialize(htm, cache_ttl: 300)
    @htm = htm
    @cache = {}
    @cache_ttl = cache_ttl
  end

  def recall(topic, **args)
    cache_key = [topic, args].hash

    if cached = @cache[cache_key]
      return cached[:results] if Time.now - cached[:time] < @cache_ttl
    end

    results = @htm.recall(topic, **args)
    @cache[cache_key] = { results: results, time: Time.now }
    results
  end
end
```

## Troubleshooting

### No Results

```ruby
results = htm.recall("xyz", timeframe: "last week")

if results.empty?
  # Try wider timeframe
  results = htm.recall("xyz", timeframe: "last month")

  # Try different strategy
  results = htm.recall(
    "xyz",
    timeframe: "last month",
    strategy: :vector  # More flexible
  )

  # Try related terms
  results = htm.recall(
    "xyz related similar",
    timeframe: "last month",
    strategy: :vector
  )
end
```

### Low-Quality Results

```ruby
# Filter by similarity threshold (results of a :vector or :hybrid recall with raw: true)
good_results = results.select do |m|
  m['similarity'].to_f > 0.7  # Only high-quality matches
end

# Or boost limit and take top results
htm.recall("...", timeframe: "last month", strategy: :vector, limit: 100, raw: true)
  .sort_by { |m| -m['similarity'].to_f }
  .first(10)
```

### LLM Provider Connection Issues

If vector search fails (LM Studio server not running, API key invalid, etc.):

```ruby
begin
  results = htm.recall("...", strategy: :vector)
rescue => e
  warn "Vector search failed: #{e.message}"
  warn "Falling back to full-text search"
  results = htm.recall("...", strategy: :fulltext)
end
```

## Next Steps

- [**Context Assembly**](context-assembly.md) - Use recalled memories with your LLM
- [**Search Strategies**](search-strategies.md) - Deep dive into search algorithms
- [**Working Memory**](working-memory.md) - Understand how recall populates working memory

## Complete Example

```ruby
require 'htm'

htm = HTM.new(robot_name: "Search Demo")

# Add test memories
htm.remember(
  "Chose PostgreSQL for its reliability and ACID compliance",
  tags: ["database:postgresql", "architecture:decisions"],
  metadata: { category: "decision" }
)

htm.remember(
  "conn = PG.connect(dbname: 'mydb')",
  tags: ["database:postgresql", "ruby:patterns"],
  metadata: { category: "code" }
)

# Vector search: Semantic understanding
puts "=== Vector Search ==="
vector_results = htm.recall(
  "data persistence strategies",
  strategy: :vector,
  limit: 10,
  raw: true
)

vector_results.each do |m|
  puts "#{m['content'][0..80]}..."
  puts "  Similarity: #{m['similarity']}"
  puts
end

# Full-text search: Exact keywords
puts "\n=== Full-text Search ==="
fulltext_results = htm.recall(
  "PostgreSQL",
  strategy: :fulltext,
  limit: 10,
  raw: true
)

fulltext_results.each do |m|
  puts "#{m['content'][0..80]}..."
  puts "  Rank: #{m['rank']}"
  puts
end

# Hybrid search: Best of both
puts "\n=== Hybrid Search ==="
hybrid_results = htm.recall(
  "database connection setup",
  strategy: :hybrid,
  limit: 10,
  raw: true
)

hybrid_results.each do |m|
  puts "#{m['content'][0..80]}..."
  puts "  Similarity: #{m['similarity']}"
  puts
end
```
