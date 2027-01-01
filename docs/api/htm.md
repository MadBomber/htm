# HTM Class

The main interface for HTM's intelligent memory management system.

## Overview

`HTM` is the primary class that orchestrates the two-tier memory system:

- **Working Memory**: Token-limited active context for immediate LLM use
- **Long-term Memory**: Durable PostgreSQL storage with vector embeddings

Key features:

- Never forgets unless explicitly told (`forget` is a recoverable soft delete by default)
- RAG-based retrieval (temporal + semantic search)
- Multi-robot "hive mind" - all robots share global memory via content deduplication
- Hierarchical tagging for knowledge organization
- Hybrid search: fulltext, vector and tag rankings merged by Reciprocal Rank Fusion
- Event time, validity, timelines and epistemic status on every memory

## Class Definition

```ruby
class HTM
  attr_reader :robot_id, :robot_name, :working_memory, :long_term_memory, :namespace, :session
end
```

## Initialization

### `new(**options)` {: #new }

Create a new HTM instance.

```ruby
HTM.new(
  working_memory_size: 128_000,
  robot_name: nil,
  db_config: nil,
  db_cache_size: 1000,
  db_cache_ttl: 300,
  namespace: nil,
  session: nil
)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `working_memory_size` | Integer | `128_000` | Maximum tokens for working memory |
| `robot_name` | String, nil | `"robot_#{uuid[0..7]}"` | Human-readable name |
| `db_config` | Hash, nil | `HTM::Database.default_config` | Database configuration handed to `LongTermMemory` (see note) |
| `db_cache_size` | Integer | `1000` | Query cache size (0 to disable) |
| `db_cache_ttl` | Integer | `300` | Cache TTL in seconds |
| `namespace` | String, nil | `HTM.config.namespace` | Where everything this instance remembers goes and everything it reads comes from. See [Namespaces and Sessions](../guides/namespaces.md) |
| `session` | String, nil | `nil` | The conversation this instance belongs to: the default for `remember(session:)`. It limits nothing that is read |

The database connection is process-wide: the first `HTM.new` opens it from the HTM configuration (`HTM_DATABASE__URL` or the `database.*` settings), and `db_config` does not change which database is used. The connection pool is shared by every HTM instance in the process. Size it and set its timeouts with `database.pool_size`, `database.timeout` and `database.statement_timeout` (see [Configuration](../guides/configuration.md#database-configuration)).

#### Returns

- `HTM` instance

#### Examples

```ruby
# Basic initialization
htm = HTM.new(robot_name: "Code Assistant")

# Custom working memory size
htm = HTM.new(
  robot_name: "Large Context Bot",
  working_memory_size: 256_000
)

# With caching disabled
htm = HTM.new(
  robot_name: "No Cache Bot",
  db_cache_size: 0
)
```

---

## Instance Attributes

### `robot_id` {: #robot_id }

Unique integer identifier for this robot instance.

- **Type**: Integer
- **Read-only**: Yes

```ruby
htm.robot_id  # => 42
```

### `robot_name` {: #robot_name }

Human-readable name for this robot.

- **Type**: String
- **Read-only**: Yes

```ruby
htm.robot_name  # => "Code Assistant"
```

### `working_memory` {: #working_memory }

The working memory instance.

- **Type**: `HTM::WorkingMemory`
- **Read-only**: Yes

```ruby
htm.working_memory.token_count  # => 45234
```

### `long_term_memory` {: #long_term_memory }

The long-term memory instance.

- **Type**: `HTM::LongTermMemory`
- **Read-only**: Yes

```ruby
htm.long_term_memory.stats  # => {...}
```

---

### `namespace` and `session` {: #namespace }

The [namespace](../guides/namespaces.md) the instance reads and writes, and the session it puts on what it remembers (`nil` when none was given).

```ruby
htm.namespace  # => "customer-42"
htm.session    # => "conversation-7"
```

**Read-only**

---

## Public Methods

### `remember(content, tags:, metadata:, occurred_at:, ...)` {: #remember }

Remember new information by storing it in long-term memory.

```ruby
remember(content, tags: [], metadata: {},
         occurred_at: nil, occurred_until: nil, valid_from: nil, valid_until: nil,
         supersedes: nil, reason: nil, transition: nil,
         status: :asserted, confidence: nil, evidence: nil, entities: [],
         gate: :all, session: @session)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `content` | String | *required* | The information to remember |
| `tags` | Array\<String\> | `[]` | Manual tags to assign (in addition to auto-extracted tags); each must be lowercase alphanumeric/hyphen levels joined by colons |
| `metadata` | Hash | `{}` | Arbitrary key-value metadata stored as JSONB. Keys must be strings or symbols. |
| `occurred_at` | Time, Date, String | `nil` | When it happened (ISO8601 or natural language). Default: a time the content states (when `event_time.infer` is on), else now. See [Event Time](../guides/event-time.md) |
| `occurred_until` | Time, Date, String | `nil` | When it stopped happening, for a span |
| `valid_from` | Time, Date, String | `nil` | When the stated state became true (default: `occurred_at`) |
| `valid_until` | Time, Date, String | `nil` | When the stated state stopped being true |
| `supersedes` | Integer, Array\<Integer\> | `nil` | Active nodes this memory replaces. They are retired in the same transaction: soft-deleted, `valid_until` ended, and linked from the new node by a `supersedes` link. See [Memory Timelines](../guides/timeline.md) |
| `reason` | String | `nil` | Why the superseded nodes are wrong now (stored on the link) |
| `transition` | String, Symbol | `nil` | The kind of change: `removed`, `restored` or `changed` |
| `status` | Symbol, String | `:asserted` | How it is known: `:asserted`, `:extracted`, `:inferred` or `:hypothesis` (applies to a new node only). See [Epistemic Status](../guides/epistemic-status.md) |
| `confidence` | Float | `nil` | Confidence in it, 0 to 1 (unrated when nil; applies to a new node only) |
| `evidence` | Integer, Array\<Integer\> | `nil` | Nodes it rests on; each is linked `derived_from` in the same transaction (also when the content was already stored) |
| `entities` | Array\<Hash\> | `[]` | Entities the content is known to mention, each `{ name:, type: }` (and `surface_text:` when the content writes it another way). They are linked at once, whatever `entity.enabled` says. See [Entities](../guides/entities.md) |
| `gate` | Symbol | `:all` | What the write gate examines when `write_gate.mode` is `warn` or `strict`: `:all`, `:secrets` or `:none`. In `strict` mode flagged content raises `HTM::RejectedError` and nothing is stored. See [Write Gate and Hygiene](../guides/write-gate.md) |
| `session` | String, nil | the instance's | The session the memory belongs to (`nil` for none). Content already stored keeps the session it has. See [Sessions](../guides/namespaces.md#sessions) |

#### Returns

- `Integer` - Database ID of the memory node

#### Raises

- `HTM::ValidationError` - `content` is nil, blank or over 1,000,000 bytes; `tags` is not an Array or holds a malformed tag; `metadata` is invalid; a time cannot be parsed or a span ends before it starts; a `supersedes` id is not an active node; `transition` or `status` is not a known kind; `confidence` is outside 0 to 1; an `evidence` id is unknown; or `entities` is not a list of `{ name:, type: }`
- `HTM::RejectedError` - the write gate refused the content (`write_gate.mode` `strict`)
- `HTM::EntityError` - a blank entity name or a type that is not configured

#### Side Effects

- Stores node in PostgreSQL with content deduplication (via SHA-256 hash)
- Creates/updates `robot_nodes` association for this robot
- Adds node to working memory (evicts if needed)
- Enqueues background jobs for embedding generation and tag extraction (new nodes only; an existing node only gets the manual `tags`)
- Enqueues proposition extraction when `extract_propositions` is enabled (new nodes whose status is not `extracted`)
- Retires the `supersedes` nodes and links the `evidence` nodes, in the same transaction as the node
- Updates robot activity timestamp

#### Content Deduplication

When `remember()` is called:

1. A SHA-256 hash of the content is computed
2. If an active node with the same hash exists, it is reused. Otherwise a node that was plainly forgotten is restored. A node retired by a supersede, merge or archive is never revived: identical text after a change becomes a new state in the timeline
3. A new `robot_nodes` association is created (or `remember_count` is incremented)
4. This ensures identical memories are stored once but can be "remembered" by multiple robots

#### Examples

```ruby
# Basic usage
node_id = htm.remember("PostgreSQL supports vector similarity search via pgvector")

# With manual tags
node_id = htm.remember(
  "Time-series data works great with hypertables",
  tags: ["database:timescaledb", "performance"]
)

# With metadata
node_id = htm.remember(
  "User prefers dark mode for all interfaces",
  metadata: { category: "preference", priority: "high", source_app: "settings" }
)

# With both tags and metadata
node_id = htm.remember(
  "API rate limit is 1000 requests per minute",
  tags: ["api:rate-limiting", "infrastructure"],
  metadata: { environment: "production", version: 2 }
)

# Multiple robots remembering the same content
robot1 = HTM.new(robot_name: "assistant_1")
robot2 = HTM.new(robot_name: "assistant_2")

# Both robots remember the same fact - stored once, linked to both
robot1.remember("Ruby 3.3 was released in December 2023")
robot2.remember("Ruby 3.3 was released in December 2023")
# Same node_id returned, remember_count incremented for robot2
```

#### Notes

- Embeddings and hierarchical tags are generated asynchronously via background jobs
- Content is stripped of leading and trailing whitespace before it is stored
- Token count is calculated automatically using the configured token counter
- Metadata is stored in a JSONB column with a GIN index for efficient queries

---

### `recall(topic, **options)` {: #recall }

Recall memories from long-term storage using RAG-based retrieval.

```ruby
recall(
  topic,
  timeframe: nil,
  limit: 20,
  strategy: :fulltext,
  with_relevance: false,
  query_tags: [],
  raw: false,
  metadata: {},
  time_axis: :event,
  as_of: nil,
  include_history: false,
  status: nil,
  min_confidence: nil,
  entity: nil,
  entities: nil,
  entity_match: :any,
  entity_type: nil,
  explain: false,
  rerank: nil,
  now: nil,
  namespace: nil,
  session: nil,
  tags: [],
  tag_match: :any,
  sources: nil,
  observe: true,
  offset: 0,
  distinct: nil,
  embedding_service: nil,
  node_ids: nil
)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `topic` | String, nil | *required* | Topic to search for. `nil` or blank with at least one filter lists what the filters keep, latest first, and asks no model. Without a filter a blank String finds nothing, and `nil` is an error |
| `timeframe` | nil, Range, Array\<Range\>, Date, DateTime, Time, String, `:auto` | `nil` | Time filter on event time (no filter when nil); see below |
| `limit` | Integer | `20` | Maximum number of nodes to retrieve |
| `strategy` | Symbol | `:fulltext` | Search strategy (`:vector`, `:fulltext`, `:hybrid`) |
| `with_relevance` | Boolean | `false` | Score results with `LongTermMemory#search_with_relevance` (adds `relevance` and `tags`); uses vector candidates for `:vector`/`:hybrid`, full-text candidates for `:fulltext` |
| `query_tags` | Array\<String\> | `[]` | Tags that raise the tag score (only with `with_relevance: true`) |
| `metadata` | Hash | `{}` | Only memories whose metadata has every key with the value given. An Array means one of its values. A stored list matches by any value it holds. `HTM::MetadataMatch.of(other_key: value)` among the values joins another key by "or". See [Filtering by Metadata](../guides/recalling-memories.md#filtering-by-metadata) |
| `raw` | Boolean | `false` | Return full node hashes instead of content strings |
| `time_axis` | Symbol | `:event` | What `timeframe` reads: `:event` (when it happened; spans overlapping the range match) or `:recorded` (`created_at`) |
| `as_of` | Time, Date, String | `nil` | Only memories whose state was true at this moment (`valid_from`/`valid_until`). It does not move the clock; see `now` |
| `include_history` | Boolean | `false` | Follow each result with the earlier states it replaced. Raw rows gain `status` and `history_note`; strings are prefixed with the note, e.g. `"(superseded by #41 on 2026-03-03: moved) Alice lives in Paris"`. Earlier states do not join working memory, and the result can be longer than `limit` |
| `status` | Symbol, String, Array | `nil` | Only memories with these epistemic statuses (an array or a comma-separated string). Raw rows always carry `epistemic_status`, `confidence`, `evidence` and `conflicts` |
| `min_confidence` | Float | `nil` | Only memories at least this confident; an unrated memory counts as 1.0 |
| `now` | Time, Date, String | `nil` | The moment the question is asked (the current time when nil). Relative time phrases, and a memory's age under `with_relevance`, are measured from it; without an explicit `timeframe`, memories from after it are left out. See [Asking as of Another Moment](../guides/recalling-memories.md#asking-as-of-another-moment) |
| `entity` | String, Integer, `HTM::Models::Entity` | `nil` | Only memories that mention this entity (name, alias, id or record). A name memory does not know matches nothing |
| `entities` | Array | `nil` | Only memories that mention these entities |
| `entity_match` | Symbol | `:any` | `:any` of the entities, or `:all` of them |
| `entity_type` | String, Symbol, Array | `nil` | Only memories that mention an entity of the type(s); also the types an entity name is looked up in |
| `explain` | Boolean | `false` | Add an `explain` hash to each result: its rank and raw score in each search that found it, its RRF score (hybrid) and any later adjustment. Returns full node hashes, as `raw: true` does. See [Explaining Results](../guides/recalling-memories.md#explaining-results) |
| `rerank` | Boolean | `nil` | `:hybrid` only: `false` keeps the fused order, `true` [reranks](../guides/search-strategies.md#reranking) the fused candidates, `nil` does what `rerank.enabled` says (on by default). `true` with another strategy or with `with_relevance: true` raises `HTM::ValidationError` |
| `namespace` | String, Array\<String\>, `:all` | `nil` | Read this namespace, these, or every one, instead of the instance's own. Raw rows then have a `namespace`. See [Reading several](../guides/namespaces.md#reading-several) |
| `session` | String, Array\<String\> | `nil` | Only memories remembered in this session, or these |
| `node_ids` | Integer, Array\<Integer\> | `nil` | Only these memories, at most 1,000,000. `nil` filters nothing; an empty list matches nothing. See [Filtering by Memory](../guides/recalling-memories.md#filtering-by-memory) |
| `tags` | Array\<String\> | `[]` | Only memories with these tags, or with a tag under one of them. `query_tags` only raises a score; this is a filter |
| `tag_match` | Symbol | `:any` | `:any` of the tags, or `:all` of them |
| `sources` | Array\<Symbol\> | `nil` | `:hybrid` only: the searches to fuse, from `:fulltext`, `:tags`, `:vector`, `:entities`, `:relationships`, in place of what `search.disabled_sources` leaves. Without `:tags` no model reads the topic; without `:vector` it is not embedded |
| `observe` | Boolean | `true` | `false` only looks: working memory, access counts, the robot's activity and the recall log stay as they are |
| `embedding_service` | Object, nil | `nil` | Embeds the topic in place of HTM for `:vector` and `:hybrid`: its `embed_query(topic)` returns the vector. See [Giving a vector you already have](../guides/recalling-memories.md#giving-a-vector-you-already-have) |
| `offset` | Integer | `0` | Results to skip, for the next page: `offset: 40, limit: 20` is the third. Not with `with_relevance`. See [Paging](../guides/recalling-memories.md#paging) |
| `distinct` | String, Symbol | `nil` | A top-level metadata key that tells documents apart which are stored as several memories, such as `"document_id"`. Each result is the best memory of another document, so `limit` and `offset` count documents. Memories without the key are left out. Across several namespaces the key must be unique. Not with `include_history`. See [Documents Stored in Pieces](../guides/recalling-memories.md#documents-stored-in-pieces) |

#### Timeframe Formats

- `nil` - no time filter (default)
- `Range` of Times - `(Time.now - 7*24*3600)..Time.now`; a `Date` at its end covers that whole day
- `Array<Range>` - several windows, OR'd together
- `Date`, `DateTime`, `Time` - the whole day containing it
- `:auto` - extract the time expression from `topic` and search for the rest ("what did we discuss last week about PostgreSQL")
- `String` - an ISO8601 date, an ISO8601 range, or a natural-language expression parsed by `HTM::TimeframeExtractor`, for example:
    - `"2026-03-01"` (that day), `"2026-03-01..2026-03-31"` (a date side covers its whole day; times such as `2026-03-01T10:00:00Z` are exact)
    - `"yesterday"`, `"today"`, `"this morning"`, `"last night"`
    - `"last week"`, `"this week"`, `"last month"`, `"this month"`, `"last year"` (calendar periods; `this ...` runs to now)
    - `"last 30 days"`, `"past 24 hours"`, `"in the last two weeks"`, `"last few days"`, `"past week"`, `"last hour"` (a window ending now)
    - `"recently"` (the last 3 days to now)
    - `"since March 1, 2026"` (from then to now), `"March 3, 2025"` (that day)
    - `"the last week of August 2023"`, `"the first Monday of May"`, `"the second half of last year"`, `"the last quarter of 2025"` (a [part of a named period](../guides/recalling-memories.md#parts-of-a-named-period))
    - `"3 days ago"`, `"an hour ago"`, `"2 weeks ago"`, `"a month ago"` (the whole day, clock hour, week from `week_start`, or calendar month it falls in)

A blank string means no time filter. Any other string HTM does not recognize (`"all time"`, `"2026-02-30"`) raises `HTM::ValidationError`.

#### Search Strategies

| Strategy | Description | Use Case |
|----------|-------------|----------|
| `:vector` | Semantic similarity using embeddings | Find conceptually related content |
| `:fulltext` | PostgreSQL full-text search | Find exact terms and phrases |
| `:hybrid` | Vector + fulltext + tag + entity matching | Best accuracy with tag boosting |

#### Hybrid Search

When using the `:hybrid` strategy:

1. Tags are extracted from the query by the tag LLM and matched against stored tags, and entities the query names are looked up
2. Fulltext, tag, vector (nearest neighbour) and entity candidates are gathered independently from all nodes
3. The rankings are merged with Reciprocal Rank Fusion: `rrf_score = Σ 1/(60 + rank)`
4. A node found by several searches gets a higher `rrf_score`; [reranking](../guides/search-strategies.md#reranking) then settles near-ties, unless `rerank: false`

See [`LongTermMemory#search_hybrid`](long-term-memory.md#search_hybrid).

#### Returns

- `Array<String>` - Content strings (when `raw: false`, default)
- `Array<Hash>` - Full node hashes (when `raw: true`)

When `raw: true`, each hash has String keys:

```ruby
{
  "id" => 123,                       # Database ID
  "content" => "...",                # Node content
  "access_count" => 5,               # Times accessed
  "created_at" => 2025-01-15 ...,    # When HTM stored it
  "occurred_at" => 2025-01-14 ...,   # When it happened
  "token_count" => 125,              # Token count
  # strategy-specific scores:
  #   :fulltext - "rank", "match_type" ("tsvector" or "trigram")
  #   :vector   - "similarity"
  #   :hybrid   - "rrf_score", "sources", "similarity", "text_rank", "matched_tags", ...
  #   with_relevance: true - "relevance" (0-10), "tags"
  "epistemic_status" => "asserted",  # always added for raw results
  "confidence" => nil,
  "evidence" => [],                  # ids of the nodes it rests on
  "conflicts" => []                  # recorded conflicts with other nodes
}
```

#### Side Effects

None with `observe: false`. Otherwise:

- Adds recalled nodes to working memory (earlier states from `include_history` are not added)
- Evicts existing nodes if working memory is full
- Increments `access_count` and sets `last_accessed` on the returned nodes
- Updates robot activity timestamp
- While `recall_log.enabled` is set, writes one row to the recall log (see [The Recall Log](#recall_log))

#### Raises

- `HTM::ValidationError` - an invalid option value (strategy, timeframe type, limit, `query_tags`, metadata, `time_axis`, `as_of`, `now`, `status`, `min_confidence`, `entity_match`, `entity_type`, `explain`, `rerank`, `namespace`, `session`, `tags`, `tag_match`, `sources`, `observe`, `offset`, `distinct`, `embedding_service`), `distinct` together with `include_history`, or a `nil` topic without a filter
- `ArgumentError` - an unknown option

#### Examples

```ruby
# Basic usage (returns content strings)
memories = htm.recall("PostgreSQL")
# => ["PostgreSQL supports vector search...", "PostgreSQL with pgvector..."]

# Get full node hashes
nodes = htm.recall("PostgreSQL", raw: true)
# => [{"id" => 1, "content" => "...", "rank" => 1.06, ...}, ...]

# Vector semantic search
memories = htm.recall(
  "database performance optimization",
  timeframe: "last week",
  strategy: :vector
)

# Fulltext search for exact phrases
memories = htm.recall(
  "PostgreSQL connection pooling",
  timeframe: "in the last 30 days",
  strategy: :fulltext,
  limit: 10
)

# Hybrid search (fulltext + vector + tags)
memories = htm.recall(
  "API rate limiting implementation",
  timeframe: "this month",
  strategy: :hybrid,
  limit: 15,
  raw: true
)

# Check matching tags for a query
matching_tags = htm.long_term_memory.find_query_matching_tags("PostgreSQL")
# => ["database:postgresql", "database:postgresql:extensions"]

# Custom time range
start_time = Time.new(2025, 1, 1)
end_time = Time.now

memories = htm.recall(
  "security vulnerabilities",
  timeframe: start_time..end_time,
  limit: 50
)

# Filter by metadata
memories = htm.recall(
  "user preferences",
  metadata: { category: "preference" }
)
# => Returns only nodes whose metadata has category "preference"

# Combine metadata with other filters
memories = htm.recall(
  "API configuration",
  timeframe: "last month",
  strategy: :hybrid,
  metadata: { environment: "production", version: 2 },
  raw: true
)
# => Returns production configs with version 2, sorted by relevance
```

#### Performance Notes

- Vector search: Best for semantic understanding; embeds the query (an LLM call) and only finds nodes that have an embedding
- Fulltext search: Fastest for exact matches, no LLM call
- Hybrid search: Combines vector + fulltext + tags with RRF; embeds the query and extracts tags from it (two LLM calls)

---

#### The Recall Log {: #recall_log }

While `recall_log.enabled` is set (it is off by default), each `recall` writes one row to the recall log: the query, the options that were set, the robot, and the returned node ids with their scores, never their content. `HTM::RecallLog` reads it:

```ruby
HTM::RecallLog.recent(limit: 5, robot_id: nil)   # the latest recalls, newest first
# => [{ id: 97, query: "pgvector index limits", strategy: "hybrid", filters: { "limit" => 50 },
#       robot_id: 3, robot: "Code Helper", results: [{ "id" => 1905, "score" => 0.0307 }],
#       node_ids: [1905], result_count: 1, created_at: 2026-12-15 11:15:29 -0600 }]

HTM::RecallLog.for_node(1905, limit: 20)         # the recalls that returned node 1905
# => the same entries, each with rank: (the node's position in that recall, 1 being first) and score:
```

`limit` defaults to 20 and is capped at 1000. `HTM::NodeView.recall_log_entries(entries)` gives the entries with ISO8601 times. See [The Recall Log](../guides/recalling-memories.md#the-recall-log).

### `count(topic = nil, **matching)` {: #count }

How many memories a search matches in all, as an Integer: the `total` of [`facets`](#facets), with the same options.

```ruby
htm.count("amyloid", tags: ["mesh:diseases"])   # => 159
htm.count                                       # => 32784, everything in the namespace
htm.count("amyloid", distinct: "document_id")    # => 57 documents, however many memories each is stored in
```

---

### `facets(topic = nil, by:, except:, ids:, **matching)` {: #facets }

Counts the memories a search matches, in all and by value. The counts are over every match, not over the rows a recall returns. See [Counting and Narrowing](../guides/recalling-memories.md#counting-and-narrowing).

```ruby
facets(topic = nil, by: {}, except: [], ids: false, **matching)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `topic` | String, nil | `nil` | What to search for; nil or blank counts what the filters keep, and without filters everything |
| `by` | Hash | `{}` | What to count by; see below |
| `except` | Symbol, Array\<Symbol\> | `[]` | Facets counted as if the filter on the same thing were off, so the values not chosen keep their counts |
| `ids` | Boolean | `false` | List the ids of the matches, latest first, at most 1,000; with `distinct` the values of that key, best match first |
| `distinct` | String, Symbol | `nil` | Count documents: the total and every facet count are numbers of different values of this top-level metadata key. Memories without it are left out. Across several namespaces the key must be unique. See [Documents Stored in Pieces](../guides/recalling-memories.md#documents-stored-in-pieces) |
| `min_similarity` | Float | `0.7` | How close a vector match has to be. `recall` has no such limit and also lists memories further away |
| other options | | | Those of [`recall`](#recall) that decide what matches: `strategy`, `sources`, `timeframe`, `time_axis`, `as_of`, `now`, `metadata`, `tags`, `tag_match`, `entity`, `entities`, `entity_match`, `entity_type`, `status`, `min_confidence`, `namespace`, `session`, `node_ids`. Also `embedding_service`, which embeds the topic in place of HTM |

| Key of `by` | Value | Counts |
|-------------|-------|--------|
| `tags` | `true` or `{ under:, depth:, limit: }` | The stored tags, or those below `under`. With `depth`, the paths exactly that many levels below it. A memory counts for its tag and all above it |
| `metadata` | a key, a list of keys, or `{ key => { limit: } }` | The values of each key, with their JSON type. A stored list counts for each of its values |
| `entity_type` | `true` | The types of the entities mentioned; with an `entity_type:` filter only those it names |
| `entities` | `true` or `{ type:, limit: }` | The entities mentioned, by name; with an `entity_type:` filter only those of its types. `type` lists the names an entity of that type has |
| `time` | `:year`, `:month`, `:day` or `{ by:, zone:, limit: }` | The periods, on `time_axis`; with a `timeframe:` only those it reaches. A span counts in each period it touches. The default `zone` is Ruby's, in which `timeframe:` is read too; an unknown name is an error |

`limit` is the number of values, the most frequent ones: 20 by default and at most 1,000. `time` lists every period up to that maximum.

#### Returns

```ruby
{
  total: 159,
  total_is: :exact,        # or :capped: the vector search left close memories out, so the total is a minimum
  capped: [],              # facets whose counts are minimums for that reason, e.g. [:tags, :time]
  ids: [812, 790],         # only with ids: true; with distinct: ["doc-12", "doc-7"]
  tags: { "mesh:diseases:dementia" => 41 },
  metadata: { "journal" => { "Cell Rep" => 12 }, "year" => { 2024 => 31 } },
  entity_type: { "gene" => 88 },
  entities: { "APP" => 70 },
  time: { 2024 => 31, 2025 => 44 }   # "2024-03" by month, "2024-03-05" by day
}
```

Only the facets asked for are present. `total_is` and `capped` can differ: a facet in `except` counts a larger set of matches than the total. A vector search is reported as capped when more than 1,000 memories are close enough. The HNSW index is approximate, so even an `:exact` vector count can miss a few memories.

#### Side Effects

None. It writes nothing, and the tag model never reads the topic. `strategy: :vector` and `:hybrid` embed the topic, unless `sources` leaves out `:vector`.

#### Raises

- `HTM::ValidationError` - an invalid option value
- `ArgumentError` - an option that does not decide what matches, such as `limit`

---

### `timeline(subject, entity:, strategy:, limit:, max_depth:)` {: #timeline }

The history of a memory: every state it went through and each change between them, oldest first.

```ruby
timeline(subject = nil, entity: nil, strategy: :fulltext, limit: 5, max_depth: 25)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `subject` | Integer, String | `nil` | A node id (any state in the history, retired or not), or a query whose top matches seed the histories |
| `entity` | String, Integer, `HTM::Models::Entity` | `nil` | An entity whose memories' histories to return; used in place of `subject` |
| `strategy` | Symbol | `:fulltext` | Search strategy for a query |
| `limit` | Integer | `5` | Matches to seed from |
| `max_depth` | Integer | `25` | Links to follow at most |

#### Returns

`Array<Hash>`: one `{ node_ids:, entries: }` per distinct history. Entries are sorted by time:

- `{ type: 'state', node_id:, content:, status:, epistemic_status:, confidence:, at:, valid_from:, valid_until:, occurred_at:, recorded_at:, deleted_at: }`
- `{ type: 'transition', kind:, transition:, at:, node_id:, replaces:, reason:, robot_id: }`

#### Raises

- `HTM::ValidationError` - an empty subject, a `max_depth` that is not a positive Integer, or an invalid search option
- `HTM::NotFoundError` - an unknown node id

#### Example

```ruby
paris  = htm.remember("Alice lives in Paris", valid_from: "2025-01-01")
berlin = htm.remember("Alice lives in Berlin", supersedes: paris, reason: "moved", transition: :changed)

htm.timeline(berlin).first[:entries].map { it[:type] == 'state' ? it[:status] : it[:transition] }
# => ["superseded", "changed", "current"]
```

---

### `confirm(node_id, evidence:, reason:, confidence:)` {: #confirm }

Upgrade a memory to `asserted` on the strength of other memories.

```ruby
confirm(node_id, evidence:, reason: nil, confidence: nil)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `node_id` | Integer | *required* | The active node to confirm |
| `evidence` | Integer, Array\<Integer\> | *required* | Nodes that confirm it (at least one, not itself) |
| `reason` | String | `nil` | Why the evidence settles it (stored on each link) |
| `confidence` | Float | `nil` | Its new confidence (unchanged when nil) |

#### Returns

`Hash`: `{ node_id:, epistemic_status: 'asserted', prior_status:, confidence:, evidence: }`. Each evidence node gets a `confirms` link to the node that keeps `prior_status`.

#### Raises

- `HTM::ValidationError` - no evidence, the node as its own evidence, an unknown evidence id, or a bad confidence
- `HTM::NotFoundError` - the node is not active

---

### `session_nodes(id)` {: #session_nodes }

The active memories of one session, in the order they were remembered, as `HTM::Models::Node` records. Propositions extracted from them are left out. Raises `HTM::ValidationError` for a blank id.

```ruby
htm.session_nodes(conversation.id).map(&:content)
```

---

### `first_mention(topic, strategy:, limit:, timeframe:)` {: #first_mention }

When was something first mentioned, and can memory establish it?

```ruby
first_mention(topic, strategy: :fulltext, limit: 50, timeframe: nil)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `topic` | String | *required* | What to look for |
| `strategy` | Symbol | `:fulltext` | Search strategy |
| `limit` | Integer | `50` | Matches to judge at most |
| `timeframe` | as for `recall` | `nil` | Optional time filter |

#### Returns

`Hash`: `{ topic:, established:, earliest_direct:, earlier_indirect:, earliest_known:, matches: }`. Direct evidence is an `asserted` or `extracted` match with a known event time (`time_source` is not `inferred`); everything else is indirect. `established` is true only when there is direct evidence and no indirect match is earlier. Each entry is `{ node_id:, content:, epistemic_status:, confidence:, at:, time_source:, evidence: }`.

#### Raises

- `HTM::ValidationError` - an empty topic or an invalid option

#### Example

```ruby
seen  = htm.remember("Alice moved to Berlin", occurred_at: "2026-03-01")
guess = htm.remember("Alice was in Berlin by then", status: :inferred, evidence: [seen], occurred_at: "2026-01-01")

htm.first_mention("Berlin").values_at(:established, :earliest_known)
# => [false, 2026-01-01 00:00:00]
```

---

### `forget(node_id, soft:, confirm:)` {: #forget }

Forget a memory node. By default this is a soft delete (recoverable with `restore`); a permanent delete requires confirmation.

```ruby
forget(node_id, soft: true, confirm: nil)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `node_id` | Integer | *required* | ID of the node to forget |
| `soft` | Boolean | `true` | Soft delete (sets `deleted_at`); `false` deletes permanently |
| `confirm` | Symbol | `nil` | Must be `:confirmed` when `soft: false` |

#### Returns

- `true`

#### Raises

- `HTM::ValidationError` - `node_id` is not a positive Integer
- `ArgumentError` - `soft: false` without `confirm: :confirmed`
- `HTM::NotFoundError` - no node (active or soft-deleted) has this ID

#### Side Effects

- Soft delete: sets `deleted_at` on the node and its `robot_nodes` and `node_tags` rows. A node that is already soft-deleted is left as it is
- Permanent delete: removes the node, also when it was soft-deleted before; `robot_nodes`, `node_tags`, `node_links` and `node_relationships` rows go with it (CASCADE)
- Does the same to the [propositions](../guides/propositions.md#forgetting-a-memory) extracted from the node, except those another active memory yields too and those also remembered directly
- Removes all of them from this robot's working memory and clears cached searches
- Updates robot activity timestamp

#### Examples

```ruby
# Soft delete (recoverable)
htm.forget(123)
htm.restore(123)

# Permanent delete
htm.forget(123, soft: false, confirm: :confirmed)

# This raises ArgumentError
htm.forget(123, soft: false)
```

---

### `forget_content(content_substring, soft:, confirm:)` {: #forget_content }

Forget every node whose content contains a substring (case-insensitive).

```ruby
forget_content(content_substring, soft: true, confirm: nil)
```

#### Returns

- `Array<Integer>` - IDs of the matching nodes, all forgotten (`[]` when none match). Propositions forgotten with a match are listed only when they match too; restoring each listed ID brings everything back

#### Raises

- `ArgumentError` - blank substring, or `soft: false` without `confirm: :confirmed`

```ruby
htm.forget_content("deprecated")                                  # => [42, 56, 78]
htm.forget_content("test data", soft: false, confirm: :confirmed)
```

---

### `restore(node_id)` {: #restore }

Restore a soft-deleted node: clears `deleted_at` on it, on the propositions soft-deleted with it, and on their `robot_nodes` and `node_tags`. A proposition that was forgotten at another time stays deleted, and so does one whose content an active node holds now.

```ruby
restore(node_id)
```

#### Returns

- `true`

#### Raises

- `HTM::ValidationError` - `node_id` is not a positive Integer
- `HTM::NotFoundError` - no node has this ID
- `HTM::ValidationError` - the node is not soft-deleted
- `HTM::ValidationError` - an active node already holds the same content

---

### `purge_deleted(older_than:, confirm:)` {: #purge_deleted }

Permanently delete the nodes of the instance's namespace soft-deleted before a time. Propositions forgotten with a memory have the same `deleted_at`, so they are purged with it.

```ruby
purge_deleted(older_than:, confirm: nil)
```

#### Returns

- `Integer` - number of nodes permanently deleted

#### Raises

- `ArgumentError` - `confirm` is not `:confirmed`

```ruby
htm.purge_deleted(older_than: Time.now - 30 * 86_400, confirm: :confirmed)
```

---

### `clear_working_memory()` {: #clear_working_memory }

Empty this robot's working memory and mark its nodes as out of working memory in the database. The nodes stay in long-term memory.

#### Returns

- `Integer` - number of `robot_nodes` rows that were marked

---

### `load_file(path, force: false)` {: #load_file }

Load a markdown file into long-term memory with automatic chunking and source tracking.

```ruby
load_file(path, force: false)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `path` | String | *required* | Path to the markdown file to load |
| `force` | Boolean | `false` | Force re-sync even if file hasn't changed |

#### Returns

- `Hash` with keys:
  - `file_path` - Absolute path of the file
  - `file_source_id` - ID of the FileSource record (absent when skipped)
  - `chunks_created` - Number of new nodes created
  - `chunks_updated` - Number of existing nodes updated
  - `chunks_deleted` - Number of nodes soft-deleted
  - `skipped` - `true` when the file was unchanged and not re-read

#### Side Effects

- Creates or updates a FileSource record for tracking
- Parses YAML frontmatter and stores it on the FileSource (`frontmatter`)
- Chunks content with `MarkdownChunker` (headers, code fences, blank lines, then sentence ends; `chunk_size`/`chunk_overlap` from the configuration)
- Creates nodes for each chunk with `source_id` linking to file; a chunk's event time is the frontmatter `date:`, else the file's mtime
- Triggers async embedding and tag extraction for new nodes

#### Examples

```ruby
# Load a file
result = htm.load_file("docs/guide.md")
# => { file_path: "/abs/path/docs/guide.md", file_source_id: 1, chunks_created: 5, chunks_updated: 0, chunks_deleted: 0, skipped: false }

# Force reload even if unchanged
result = htm.load_file("docs/guide.md", force: true)

# File with frontmatter
# ---
# title: User Guide
# tags: [documentation, tutorial]
# ---
# Content here...
result = htm.load_file("docs/guide.md")
# Frontmatter stored in FileSource.frontmatter
```

---

### `load_directory(path, pattern: '**/*.md', force: false)` {: #load_directory }

Load all matching files in a directory into long-term memory.

```ruby
load_directory(path, pattern: '**/*.md', force: false)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `path` | String | *required* | Directory path to scan |
| `pattern` | String | `'**/*.md'` | Glob pattern for matching files |
| `force` | Boolean | `false` | Force re-sync all files |

#### Returns

- `Array<Hash>` - Results for each file loaded, each containing:
  - `file_path` - Path of the loaded file
  - `file_source_id` - ID of the FileSource record
  - `chunks_created` - Number of new nodes created
  - `chunks_updated` - Number of existing nodes updated
  - `chunks_deleted` - Number of nodes soft-deleted
  - `skipped` - `true` when the file was unchanged

  A file that fails to load gives `{ file_path:, error:, skipped: false }` instead.

#### Examples

```ruby
# Load all markdown files
results = htm.load_directory("docs/")

# Load with custom pattern
results = htm.load_directory("content/", pattern: "**/*.md")

# Force reload all
results = htm.load_directory("docs/", force: true)
```

---

### `nodes_from_file(file_path)` {: #nodes_from_file }

Get all nodes loaded from a specific file.

```ruby
nodes_from_file(file_path)
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `file_path` | String | Path of the source file |

#### Returns

- `Array<HTM::Models::Node>` - Nodes from the file, ordered by chunk position

#### Examples

```ruby
nodes = htm.nodes_from_file("docs/guide.md")
nodes.each do |node|
  puts "Chunk #{node.chunk_position}: #{node.content[0..50]}..."
end
```

---

### `unload_file(file_path)` {: #unload_file }

Remove a file from memory by soft-deleting all its chunks and deleting its file source.

```ruby
unload_file(file_path)
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `file_path` | String | Path of the source file to unload |

#### Returns

- `Integer` number of chunks soft-deleted (`0` if the file was not loaded)

#### Side Effects

- Soft-deletes all nodes from the file (sets `deleted_at`), plus their `node_tags` and `robot_nodes`
- Soft-deletes the propositions extracted from them, by the same rule as [`forget`](#forget)
- Removes all of them from this robot's working memory
- Destroys the FileSource record

#### Examples

```ruby
# Unload a file
htm.unload_file("docs/guide.md")

# Check if file is loaded
if htm.nodes_from_file("docs/guide.md").empty?
  puts "File not loaded"
end
```

---

### `hygiene_audit(**options)` {: #hygiene_audit }

Lists the active nodes the write gate objects to: noise (`action: :remove`) and nodes that hold a secret (`action: :review`). Read-only; reads the nodes in batches. Options: `threshold:`, `limit:`, `after_id:`, `batch_size:`, `stamped_only:`.

Returns `{ scanned:, last_id:, candidates: }`, each candidate `{ node_id:, score:, reasons:, secrets:, action:, preview: }`.

### `hygiene_clean(candidates, confirm:, threshold:)` {: #hygiene_clean }

Soft-deletes the noise among `candidates` (node ids or audit candidates). A dry run unless `confirm: :confirmed`. Every node is scored again; a node that holds a secret is never removed. `restore` undoes a removal.

Returns `{ dry_run:, remove:, removed:, secrets:, skipped: }`.

See [Write Gate and Hygiene](../guides/write-gate.md).

### `profile(entity, type:, removed:)` {: #profile }

An entity's profile: the short list of durable statements kept about it, placed ahead of recalled memories in a context. `entity` is a name, alias, id or `HTM::Models::Entity`; `removed: true` also lists the removed entries under `:removed`.

Returns `{ entity: { id:, name:, type: }, entries:, limits: { max_entries:, max_entry_length: }, counts: { entries:, active:, unsupported:, over_limit:, room: } }`. Each entry is `{ id:, entity_id:, kind:, content:, source_node_ids:, forgotten_source_ids:, status:, robot_id:, created_at:, updated_at: }`; only `:active` entries go into a context.

### `profile_add(entity, kind:, content:, sources:, type:)` {: #profile_add }

Adds an entry. `kind` is `:identity`, `:attribute`, `:relationship` or `:instruction`; `sources` are the ids of the memories it comes from, and an instruction needs at least one. Returns the entry. Raises `HTM::ProfileError` (an `HTM::ValidationError` with a `reason`) when the write breaks a rule: unknown kind, empty or too long content, full profile, duplicate, unknown source, instruction without a source.

### `profile_edit(entry_id, content:, kind:, sources:)` / `profile_remove(entry_id)` / `profile_restore(entry_id)` {: #profile_edit }

Change, soft-delete or put back one entry. What `profile_edit` is not given stays as it is. Raise `HTM::ValidationError` for an `entry_id` that is not a positive Integer and `HTM::NotFoundError` when there is no such entry.

### `profile_context(entity, max_tokens:, type:)` {: #profile_context }

The profile as the text that goes at the head of a context: a header line, then one line per active entry. Cut to whole entries when `max_tokens` is given. To get it together with working memory, use `working_memory.assemble_context(strategy:, profile: entity)`.

```ruby
note = htm.remember("Maria Okafor said: always give me measurements in metric units")
htm.profile_add("Maria Okafor", kind: :instruction, content: "Give measurements in metric units", sources: [note])
htm.profile_context("Maria Okafor")
# => "Profile of Maria Okafor (person), recalled from memory:\n- INSTRUCTION: Give measurements in metric units"
```

See [Entity Profiles](../guides/profiles.md).

## Error Handling

### ArgumentError

```ruby
# Permanent delete without confirmation
htm.forget(123, soft: false)
# => ArgumentError: Permanent deletion requires confirm: :confirmed
```

### HTM::ValidationError

```ruby
# Nil node_id
htm.forget(nil)
# => HTM::ValidationError: node_id must be a positive Integer

# Invalid timeframe
htm.recall("test", timeframe: 123)
# => HTM::ValidationError: Invalid timeframe type: Integer. Expected nil, Range, Array<Range>, Date, DateTime, Time, String, or :auto
```

### HTM::RejectedError

An `HTM::ValidationError` raised by `remember` and `load_file` when `write_gate.mode` is `strict` and the content is noise or holds a secret. Nothing was stored. `reasons`, `secrets` (labels, never the secret) and `score` say why.

```ruby
htm.remember(stack_trace)
# => HTM::RejectedError: Content was flagged by the write gate: looks like a stack trace; not stored
```

### HTM::ProfileError

An `HTM::ValidationError` raised by the profile writes when one breaks a rule. `reason` is a Symbol (`:profile_full`, `:duplicate`, `:instruction_without_source`, ...) and the message says what the limit is.

```ruby
htm.profile_add("Maria Okafor", kind: :instruction, content: "Use metric units")
# => HTM::ProfileError: an instruction is recorded only when it was explicitly given: cite the memory that gives it in sources (at least one active node)
```

### HTM::NotFoundError

```ruby
# Node doesn't exist
htm.forget(999999)
# => HTM::NotFoundError: Node not found: 999999
```

### Sequel::DatabaseError

Database failures surface as `Sequel::DatabaseError` subclasses; an unreachable database (bad `HTM_DATABASE__URL`) raises `Sequel::DatabaseConnectionError` from `HTM.new`.

## Best Practices

### Content Organization

```ruby
# Use meaningful content that stands alone
htm.remember("PostgreSQL was chosen for its reliability and pgvector support")

# Add hierarchical tags for organization
htm.remember(
  "Rate limiting implemented using Redis sliding window algorithm",
  tags: ["architecture:api:rate-limiting", "database:redis"]
)

# Let the system extract tags automatically for most content
htm.remember("The authentication system uses JWT tokens with 1-hour expiry")
# Auto-extracted tags might include: security:authentication, technology:jwt
```

### Search Strategies

```ruby
# Use hybrid to combine keyword and semantic matching
memories = htm.recall(
  "security vulnerability",
  strategy: :hybrid  # Combines vector + fulltext + tags
)

# Use vector for semantic understanding
memories = htm.recall(
  "performance issues",
  strategy: :vector  # Finds "slow queries", "optimization", etc.
)

# Use fulltext (the default) for exact terms
memories = htm.recall(
  "PostgreSQL EXPLAIN ANALYZE",
  strategy: :fulltext  # Keyword match
)
```

### Leveraging Tag Matching in Hybrid Search

```ruby
# Check which stored tags a query matches
tags = htm.long_term_memory.find_query_matching_tags("database")
# => ["database:postgresql", "database:redis", "database:timescaledb"]

# Hybrid search ranks nodes with matching tags higher
memories = htm.recall("database optimization", strategy: :hybrid, raw: true)
memories.each do |m|
  puts "Score: #{m['rrf_score']} (found by #{m['sources'].join(', ')}; tags: #{m['matched_tags'].join(', ')})"
end
```

### Multi-Robot Memory Sharing

```ruby
# Content is deduplicated across robots
assistant = HTM.new(robot_name: "assistant")
researcher = HTM.new(robot_name: "researcher")

# Both robots remember the same fact
assistant.remember("Ruby 3.3 supports YJIT by default")
researcher.remember("Ruby 3.3 supports YJIT by default")
# Node stored once, linked to both robots

# Any robot can recall shared memories
memories = assistant.recall("Ruby YJIT")
# Returns the shared memory
```

### Resource Management

```ruby
# Check working memory before large operations
if htm.working_memory.utilization_percentage > 90
  # Consider clearing working memory or using smaller limits
end

# Use appropriate limits
htm.recall("common_topic", limit: 10)  # Not 1000

# Monitor node counts (active nodes)
node_count = HTM::Models::Node.count
if node_count > 1_000_000
  # Consider archival strategy
end
```

## Class Methods

| Method | Returns | Description |
|--------|---------|-------------|
| `HTM.configure { \|config\| ... }` | `HTM::Config` | Change settings, then validate them (see [Configuration](../guides/configuration.md)) |
| `HTM.config` (alias `HTM.configuration`) | `HTM::Config` | The configuration singleton |
| `HTM.reset_configuration!` | `nil` | Drop the configuration; the next `HTM.config` rebuilds it |
| `HTM.env` | String | Current environment (`HTM_ENV` > `RAILS_ENV` > `RACK_ENV` > `development`) |
| `HTM.test?`, `HTM.development?`, `HTM.production?` | Boolean | Environment checks |
| `HTM.embed(text, role: :document)` | Array\<Float\> | Embedding from the configured provider, via `EmbeddingService.generate`; `role: :query` for text searched for |
| `HTM.embed_query(text)` | Array\<Float\> | `HTM.embed(text, role: :query)`, what the searches call |
| `HTM.extract_tags(text, existing_ontology: [])` | Array\<String\> | Tags from the configured tag provider, via `TagService.extract` |
| `HTM.extract_propositions(text, preceding_context: nil, observed_on: nil, speaker: nil, existing: nil)` | Array\<String\> | Atomic propositions, via `PropositionService.extract`; the keywords are the optional [context](../guides/propositions.md#context-for-the-extractor) of the text |
| `HTM.count_tokens(text)` | Integer | Token count from the configured counter; raises `HTM::ValidationError` if counting fails |
| `HTM.startup_prompt(robot_name: nil, user: ENV['USER'], channel: :api)` | String | System prompt telling a robot how to use HTM (`channel: :mcp` adds the MCP tool guidance) |
| `HTM.logger` | Logger | The configured logger |
| `HTM.db` | Sequel::Database | The process-wide connection, opened on first use |

## See Also

- [WorkingMemory API](working-memory.md)
- [LongTermMemory API](long-term-memory.md)
- [EmbeddingService API](embedding-service.md)
- [Database API](database.md)
