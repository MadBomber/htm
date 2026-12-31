# Adding Memories to HTM

This guide covers everything you need to know about storing information in HTM effectively.

## Basic Usage

The primary method for adding memories is `remember`:

```ruby
node_id = htm.remember(content, tags: [], metadata: {},
                       occurred_at: nil, occurred_until: nil, valid_from: nil, valid_until: nil,
                       supersedes: nil, reason: nil, transition: nil,
                       status: :asserted, confidence: nil, evidence: nil,
                       entities: [], gate: :all)
```

**Parameters:**

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `content` | String | *required* | The information to remember |
| `tags` | Array\<String\> | `[]` | Manual tags to assign (in addition to auto-extracted tags) |
| `metadata` | Hash | `{}` | Arbitrary key-value metadata stored as JSONB |
| `occurred_at` | Time, Date, String | `nil` | When it happened. Default: a time the content states ("yesterday", "March 3, 2025") when `event_time.infer` is on (the default), else now |
| `occurred_until` | Time, Date, String | `nil` | When it stopped, for an event span |
| `valid_from` | Time, Date, String | `nil` | When the stated state became true |
| `valid_until` | Time, Date, String | `nil` | When the stated state stopped being true |
| `supersedes` | Integer, Array\<Integer\> | `nil` | Active memories this one replaces; they are retired in the same transaction |
| `status` | Symbol | `:asserted` | How it is known: `:asserted`, `:extracted`, `:inferred` or `:hypothesis` |
| `confidence` | Float | `nil` | Confidence in it, 0 to 1 |
| `evidence` | Integer, Array\<Integer\> | `nil` | Memories it rests on (linked `derived_from`) |
| `reason` | String | `nil` | Why the superseded memories are wrong now |
| `transition` | String, Symbol | `nil` | `removed`, `restored` or `changed` |
| `entities` | Array\<Hash\> | `[]` | Entities the memory is about, each with `name:`, `type:` and optional `surface_text:`; see [Named Entities](entities.md#remembering-with-known-entities) |
| `gate` | Symbol | `:all` | What the [write gate](write-gate.md) checks when it is on: `:all`, `:secrets` or `:none` |

The method returns the database ID of the node: a new one, or the existing node when the same content is already stored. Times are ISO8601 or natural language; see [Event Time](event-time.md). To update a fact, remember the new statement with `supersedes:`. The old one stays in its [timeline](timeline.md). To record an inference or a guess, pass `status:`, `confidence:` and `evidence:`; see [Epistemic Status](epistemic-status.md).

## How Remember Works

When you call `remember()`:

1. **Validation**: Content, tags, metadata, times, status and confidence are checked (`HTM::ValidationError` on bad input)
2. **Content hashing**: A SHA-256 hash of the content is computed
3. **Deduplication check**: If an active node has the same hash, it is reused and its `restated_count` goes up by one. A forgotten (soft-deleted) node with the same hash is restored and reused, unless a supersede, merge or archive retired it; restating a retired state creates a new node
4. **Node creation/linking**: Create a new node (with its event time, status and confidence) OR link the robot to the existing node; manual `tags:` are linked either way
5. **Working memory**: Add node to working memory (evict if needed)
6. **Background jobs**: For a new node, enqueue embedding, tag and (when enabled) proposition and entity extraction (async)

```ruby
# First robot remembers something
node_id = htm.remember("PostgreSQL supports vector similarity search")
# => 123 (new node created)

# Same content remembered again (by same or different robot)
node_id = htm.remember("PostgreSQL supports vector similarity search")
# => 123 (same node_id returned; the robot's remember_count and the node's restated_count go up)
```

### Restatements and near duplicates

Every node counts how often it was stated in `restated_count`. It starts at 1 and goes up when:

- the same content is remembered again (by any robot), or a forgotten node is restored that way;
- the propositions job extracts a proposition already stored from another source (the proposition is linked `derived_from` that source too, so a re-run over the same source counts nothing). File chunks and their propositions are left out: a file's re-sync replaces them;
- a near duplicate is merged into the node: the node takes the other's count.

It goes down only for a proposition that outlives one of its sources: when that source is permanently deleted or purged, its statement is no longer counted.

`restated_count` is separate from `access_count`, which counts how often a search returned the node. Relevance scoring weighs both (`relevance.restated_weight` and `relevance.access_weight`, 0.05 each; the restatement score is `log(count) / log(32)`, capped at 1), and the archivist leaves alone a memory stated more than `robots.archivist.max_restated_count` times.

**Near-duplicate merge** (`dedup.enabled`, off by default). When a node's embedding is stored, its nearest neighbor at or below `dedup.max_distance` (cosine) is merged with it without an LLM call: the text with more distinct words survives (then the longer, then the older one), the other is soft-deleted and linked `merged_into` it, and the survivor takes its tags, robot links, counts and event span. A pair is left alone when either is a file chunk or a proposition of one, when only one is a proposition or both are propositions of one source, when they are known different ways or one has a `valid_until`, when their entities disagree (with entity extraction on, the merge waits until both have been examined), or when their texts differ in numbers, negation or weekday and month names. Whatever it leaves alone, the consolidator team can still judge. The merge link's `process` is `dedup`.

## Content Types

HTM doesn't enforce content types - just store meaningful text that stands alone:

### Facts

```ruby
# User information
htm.remember("The user's name is Alice Thompson")

# System configuration
htm.remember("System timezone is UTC")

# Domain knowledge
htm.remember("Photosynthesis converts light energy into chemical energy in plants")
```

### Preferences

```ruby
# Communication style
htm.remember("User prefers concise answers with bullet points")

# Technical preferences
htm.remember("User prefers Ruby over Python for scripting tasks")
```

### Decisions

```ruby
# Technology choice
htm.remember(<<~DECISION)
  Decision: Use PostgreSQL with pgvector for HTM storage

  Rationale:
  - Excellent vector search via pgvector
  - Strong consistency guarantees
  - Mature ecosystem

  Alternatives considered:
  - MongoDB (rejected: eventual consistency issues)
  - Redis (rejected: limited persistence)
DECISION
```

### Code Snippets

```ruby
# Function example
htm.remember(<<~CODE)
  def parse_date(date_string)
    Date.parse(date_string)
  rescue ArgumentError
    nil
  end
CODE

# SQL query pattern
htm.remember(<<~SQL)
  SELECT u.id, u.name, COUNT(o.id) as order_count
  FROM users u
  LEFT JOIN orders o ON u.id = o.user_id
  GROUP BY u.id, u.name
  HAVING COUNT(o.id) > 10
SQL
```

## Using Tags

Tags provide hierarchical organization for your memories. HTM automatically extracts tags from content, but you can also specify manual tags.

### Hierarchical Tag Convention

Use colons to create hierarchical namespaces:

```ruby
# Manual tags with hierarchy
htm.remember(
  "PostgreSQL 17 adds MERGE statement improvements",
  tags: ["database:postgresql", "database:sql", "version:17"]
)

# Tags are used in hybrid search for relevance boosting
# A recall for "postgresql" will boost nodes with matching tags
```

### Tag Naming Conventions

```ruby
# Good: Consistent, lowercase, hierarchical
tags: ["database:postgresql", "architecture:api", "security:authentication"]

# Avoid: flat or vague terms
tags: ["stuff", "misc"]

# Rejected: tags must be lowercase letters, digits and hyphens, levels separated by colons
tags: ["PostgreSQL"]  # raises HTM::ValidationError
```

### Common Tag Patterns

```ruby
# Domain tags
tags: ["database:postgresql", "api:rest", "auth:jwt"]

# Layer tags
tags: ["layer:frontend", "layer:backend", "layer:infrastructure"]

# Technology tags
tags: ["tech:ruby", "tech:javascript", "tech:docker"]

# Project tags
tags: ["project:alpha", "project:beta"]
```

### Automatic Tag Extraction

When a node is created, a background job (GenerateTagsJob) automatically extracts hierarchical tags from the content using the configured tag LLM, with the existing tags as context. A node is linked only to its most specific tags: `database:redis` is not also linked to `database`, which is implied by the name and matched by prefix.

```ruby
# Just provide content, tags are auto-extracted
htm.remember("We're using Redis for session caching with a 24-hour TTL")
# Background job might extract: ["database:redis", "caching:session", "performance"]
```

## Using Metadata

Metadata provides flexible key-value storage for arbitrary data that doesn't fit into tags. Unlike tags (which are for hierarchical categorization), metadata is for structured data like version numbers, priorities, source systems, or any custom attributes.

### Basic Metadata Usage

```ruby
# Store with metadata
htm.remember(
  "User prefers dark mode",
  metadata: { category: "preference", priority: "high" }
)

# Multiple metadata fields
htm.remember(
  "API endpoint changed from /v1 to /v2",
  metadata: {
    category: "migration",
    version: 2,
    breaking_change: true,
    affected_services: ["web", "mobile"]
  }
)
```

### Metadata vs Tags

| Feature | Tags | Metadata |
|---------|------|----------|
| Structure | Hierarchical (colon-separated) | Flat key-value pairs |
| Type | String only | Any JSON type (string, number, boolean, array, object) |
| Search | Prefix matching (`LIKE 'ai:%'`) | JSONB containment (`@>`) |
| Purpose | Categorization & navigation | Arbitrary attributes & filtering |
| Auto-extraction | Yes (via LLM) | No (always explicit) |

### Common Metadata Patterns

```ruby
# Version tracking
htm.remember("API uses OAuth 2.0", metadata: { version: 3, deprecated: false })

# Source tracking
htm.remember("Error rate is 0.1%", metadata: { source: "monitoring", dashboard: "errors" })

# Priority/importance
htm.remember("Deploy to prod on Fridays is forbidden", metadata: { priority: "critical" })

# Environment-specific
htm.remember("Database connection limit is 100", metadata: { environment: "production" })

# Combining with tags
htm.remember(
  "Use connection pooling for better performance",
  tags: ["database:postgresql", "performance"],
  metadata: { priority: "high", reviewed: true, author: "dba-team" }
)
```

### Querying by Metadata

Use the `metadata` parameter in `recall()` to filter by metadata:

```ruby
# Find all high-priority items
htm.recall("settings", metadata: { priority: "high" })

# Find production-specific configurations
htm.recall("database", metadata: { environment: "production" })

# Combine with other filters
htm.recall(
  "API changes",
  timeframe: "last month",
  metadata: { breaking_change: true },
  strategy: :hybrid
)
```

The node's metadata must match every key you specify. An Array means one of its values; see [Filtering by Metadata](recalling-memories.md#filtering-by-metadata).

## Naming Entities

When you know who or what a memory is about, pass `entities:`. Each one is a `{ name:, type: }` Hash; add `surface_text:` when the content writes the entity another way:

```ruby
htm.remember("Kickoff with Globex", entities: [{ name: "Globex", type: :organization }])

htm.remember("Dr. Chen approved the budget",
             entities: [{ name: "Alice Chen", type: :person, surface_text: "Dr. Chen" }])
```

The memory is linked to the entities as soon as it is stored, whether or not entity extraction is enabled, and the entities are created if they are new. The type must be one of `HTM.config.entity_types`. A malformed list raises `HTM::ValidationError` and a blank name or unknown type raises `HTM::EntityError`, before anything is stored. With `entity.enabled`, HTM finds the entities itself; see [Named Entities](entities.md).

## Content Deduplication

HTM automatically deduplicates content across all robots using SHA-256 hashing.

### How It Works

```ruby
# Robot 1 remembers something
robot1 = HTM.new(robot_name: "assistant_1")
node_id = robot1.remember("Ruby 3.3 supports YJIT by default")
# => 123 (new node)

# Robot 2 remembers the same thing
robot2 = HTM.new(robot_name: "assistant_2")
node_id = robot2.remember("Ruby 3.3 supports YJIT by default")
# => 123 (same node_id! Content matched by hash)
```

### Robot-Node Association

Each robot-node relationship is tracked in `robot_nodes`:

```ruby
# Check how many times a robot has "remembered" content
rn = HTM::Models::RobotNode.first(robot_id: htm.robot_id, node_id: node_id)
rn.remember_count      # => 3 (remembered 3 times)
rn.first_remembered_at # => When first encountered
rn.last_remembered_at  # => When last tried to remember
```

## Best Practices

### 1. Make Content Self-Contained

```ruby
# Good: Self-contained, understandable without context
htm.remember(
  "Decided to use Redis for session storage because it provides fast access and automatic expiration"
)

# Bad: Requires external context
htm.remember("Use Redis")  # Why? For what?
```

### 2. Include Rich Context

```ruby
# Good: Includes rationale and alternatives
htm.remember(<<~DECISION)
  Decision: Use OAuth 2.0 for authentication

  Rationale:
  - Industry standard
  - Better security than basic auth
  - Supports SSO

  Alternatives considered:
  - Basic auth (rejected: security concerns)
  - Custom tokens (rejected: maintenance burden)
DECISION
```

### 3. Use Hierarchical Tags

```ruby
# Good: Rich tags for multiple retrieval paths
htm.remember(
  "JWT tokens are stateless authentication tokens",
  tags: ["auth:jwt", "security:tokens", "architecture:stateless"]
)

# Suboptimal: Flat or minimal tags
htm.remember("JWT info", tags: ["jwt"])
```

### 4. Keep Content Focused

```ruby
# Good: One concept per memory
htm.remember("PostgreSQL's EXPLAIN ANALYZE shows actual execution times")
htm.remember("PostgreSQL's EXPLAIN shows the query plan without executing")

# Suboptimal: Multiple unrelated concepts
htm.remember("PostgreSQL has EXPLAIN and also supports JSON and has good performance")
```

## Async Processing

Embedding generation and tag extraction are background jobs. With the default `:fiber` backend they run in the background only when `remember` is called inside an `Async` reactor; in a plain script `remember` returns after the jobs have finished. The `:thread`, `:sidekiq` and `:active_job` backends run them in the background anywhere:

### Workflow

```ruby
# 1. Node created immediately (~15ms)
node_id = htm.remember("Important fact about databases")
# Returns node_id (after the jobs below, with :fiber outside an Async reactor)

# 2. Background jobs enqueue (async)
# - GenerateEmbeddingJob runs (~100ms)
# - GenerateTagsJob runs (~1 second)
# - GenerateRelationshipsJob runs after the embedding
# - GeneratePropositionsJob runs when proposition extraction is enabled
# - GenerateEntitiesJob runs when entity extraction is enabled

# 3. Node is eventually enriched
# - embedding field populated (enables vector search)
# - tags associated (enables tag navigation and hybrid tag matching)
# - relationship edges computed (enables graph traversal)
# - proposition nodes created, each with its own embedding and tags
```

### Background Jobs

`remember` enqueues these jobs for a new node (an existing node gets none) through the configured job backend (`job.backend`, `:fiber` by default, `:inline` in the test environment):

1. **`GenerateEmbeddingJob`** — generates a vector embedding for the node; on success, enqueues `GenerateRelationshipsJob`
2. **`GenerateTagsJob`** — extracts hierarchical tags using an LLM
3. **`GenerateRelationshipsJob`** — links the node to its nearest neighbors by embedding (cosine similarity) and upserts both directions (A→B and B→A) into `node_relationships`. Tags are not a source of edges.
4. **`GeneratePropositionsJob`** — when `proposition.enabled` is true (the bundled default), breaks the content into atomic propositions stored as their own nodes; see [Propositions](propositions.md). Propositions themselves get no proposition job; file chunks do. The propositions of one memory are embedded together by `GenerateEmbeddingsBatchJob`, and tagged as `proposition.tag_mode` says: by default one `GenerateTagsJob` each.
5. **`GenerateEntitiesJob`** — when `entity.enabled` is true (off by default), finds the named entities the content mentions and links the node to them; see [Named Entities](entities.md). A proposition gets no extraction call: it inherits its source's entities. A node that gained mentions gets `GenerateRelationshipsJob` again, which also scores entity co-occurrence.

The embedding and tag jobs are enqueued together and run independently. A failed job is logged and leaves the node without that enrichment; see [When a job fails](#when-a-job-fails).

A node is linked to at most `relationships.max_neighbors` (10) neighbors whose cosine similarity reaches `relationships.min_similarity` (0.7). A proposition is never linked this way to its source or to another proposition of the same source; `node_links` already records that. Entity edges below `MIN_WEIGHT_THRESHOLD` (0.1) are skipped, and at most `MAX_EDGES_PER_NODE` (50) are stored per node. `htm db rebuild_relationships` deletes these edges and computes them again without calling an LLM.

### When a job fails

`remember` never fails because of a job. Whether the job is run again depends on the backend:

| Backend | A temporary failure | A permanent failure |
|---------|---------------------|---------------------|
| `:sidekiq` | Retried 5 times, then moved to Sidekiq's dead set | Logged, not retried; with `job.permanent_failures: :fail`, moved to the dead set at once |
| `:active_job` | Retried 5 times, then raised to your queue adapter as a failed job | Logged, not retried; with `job.permanent_failures: :fail`, raised to your queue adapter at once |
| `:inline`, `:thread`, `:fiber` | Logged, not retried | Logged, not retried |

A failure that is not going to be retried is also [recorded on the node](#failed-steps), when the step is not done on it.

**Temporary** failures may be gone later: a model call that failed (server down, timeout, HTTP 5xx, 429 or 400), an open circuit breaker, a lost, full or contended database, a network error.

**Permanent** failures stay until somebody changes something: a deleted node, a validation error, a refused API key (401, 402, 403), an unknown model, a text too long for the model, a programming error. A reply that HTM cannot use, such as text where JSON was asked for, is permanent too. The provider was up and answered, so waiting does not help, and every new try is another full model call. An extractor of your own should therefore raise an error of any other class than `ArgumentError`, `TypeError`, `NameError` or `JSON::ParserError`, and not one of HTM's, when its service is down.

**The wait.** The first retry comes after `circuit_breaker.reset_timeout` plus 5 seconds, so it finds the breaker ready to try again, and the wait doubles each time: with the default of 60 seconds about 1, 2, 4, 9 and 17 minutes, 34 in all. Up to a tenth is added at random, and Sidekiq adds a few seconds of its own. A worker process must have the same `circuit_breaker` settings as the rest of your application.

**Running a job twice is safe.** Tags, propositions, entities and edges are not stored twice, and the model is not asked again for what is stored. A node records what was answered for it in `metadata.enrichment`, under `embedding`, `tags`, `propositions` and `entities`, also when the answer was that there is nothing to store. The propositions of a memory are stored all together or not at all. A batch job that is retried handles only the nodes that are not done yet.

`GenerateTagsJob.perform(node_id:)`, called directly, tags a node afresh once its tags have been removed. To have a queue tag a node again, clear the record first: `HTM::EnrichmentStamp.clear(node_id, :tags)`.

ActiveJob's `:inline` adapter cannot run a job later, so with it a failed job is logged and not retried.

**After a longer outage**, or on a backend without retries, fill in what is missing with the `htm` command (`htm-cli` gem):

```bash
htm enrich stats         # how many memories have an embedding, tags and entities
htm enrich failed        # memories over an hour old without an embedding or tags
htm enrich process_all   # embeddings, tags, entities (when enabled) and propositions still missing
```

With Sidekiq you can also retry the jobs in its dead set.

### Failed steps

A step that failed for good leaves a record: the node, the step (`embedding`, `tags`, `propositions`, `entities` or `relationships`), the time, the error's class, the first line of its message and the number of tries. That is after a permanent failure on any backend, and after a temporary one once no retry is left (at once on `:inline`, `:thread` and `:fiber`). A node has at most one record per step. A later success of the step removes it, and so do merging the node into a duplicate and deleting it permanently. A forgotten node's records are not listed; they are back when it is restored, also when a job ran for it meanwhile. A batch job records each node it could not do with that node's own error; the nodes an outage kept it from trying get no record and are listed by `missing`.

A record says that the step is not done. A node that has the step's stamp (or, for `embedding`, a vector) gets none, so a job that fails after another job did the step leaves nothing behind. So does a failure in what follows a step that is done, such as queueing the relationships of a new vector: it is logged, and the queue still retries it or records a failed job. The exception is a rebuild (`htm entities rebuild`, `GenerateEntitiesJob.rebuild`), which works on a done step: its failure is recorded, `run_again` rebuilds, and only a rebuild or a new extraction removes the record.

`HTM::Workflows::RememberWorkflow` records its failed steps too.

```ruby
HTM::StepFailures.list(node_id: 42)      # => [#<data node_id=42, step=:tags, error_class="HTM::TagError", ...>]
HTM::StepFailures.list(step: :tags, limit: 20)  # newest first
HTM::StepFailures.node_ids(:tags)        # nodes the step failed on
HTM::StepFailures.run_again(step: :tags) # enqueue them again (also node_id:)
HTM::StepFailures.clear(42, :tags)       # drop a record without running the step
```

A record stays until the step succeeds, so it is still listed while the job run again waits in the queue.

A job that was lost (a worker killed, a queue emptied) leaves neither a record nor a stamp. `missing` lists those, together with the nodes whose job has not run yet, so give it an age:

```ruby
HTM::StepFailures.missing(:embedding, created_before: Time.now - 3600).each do |node_id|
  HTM::StepFailures.enqueue(node_id, :embedding)
end
```

Choose the steps your settings run: with `entity.enabled` off, every node is missing `entities`. `missing` has no answer for `relationships`, which leaves no stamp; `htm db rebuild_relationships` rebuilds the edges.

**Letting the queue see it.** To a job dashboard, a job that ends on a permanent failure has finished. Set `job.permanent_failures` to `:fail` (`HTM_JOB__PERMANENT_FAILURES=fail`) and the `:active_job` and `:sidekiq` backends raise `HTM::Jobs::PermanentFailure`, with the job's error as its cause, without retrying it. The queue then records a failed job that you can inspect and retry. The default is `:log`. ActiveJob's `:inline` adapter runs a job as it is enqueued, so there the error would reach the code that enqueued it: `HTM::JobAdapter` logs it and goes on, and no failed job is kept. Use an asynchronous adapter, such as Solid Queue, for `:fail` to show anything.

**Limits.** A proposition that cannot be stored does not fail the step: the others are stored, and the source's stamp says what was left out, under `metadata.enrichment.propositions.left_out`. The number of tries is exact with ActiveJob; with Sidekiq, a permanent failure that follows temporary ones counts as one.

### Immediate vs Eventual Capabilities

| Capability | Available | Notes |
|------------|-----------|-------|
| Full-text search | Immediately | Works on content |
| Basic retrieval | Immediately | By node ID |
| Vector search | After ~100ms | Needs embedding |
| Tag-enhanced search | After ~1s | Needs tags |
| Hybrid search | After ~1s | Needs embedding + tags |
| Graph traversal | After ~1-2s | Needs relationship edges |

## Working Memory Integration

When you `remember()`, the node is automatically added to working memory:

```ruby
# Remember adds to both LTM and WM
htm.remember("Important fact")

# Check working memory
puts "Nodes in WM: #{htm.working_memory.node_count}"
puts "Token usage: #{htm.working_memory.utilization_percentage}%"
```

### Eviction

If working memory is full, older/less important nodes are evicted to make room:

```ruby
# Working memory has a token budget
htm = HTM.new(working_memory_size: 128_000)  # 128K tokens

# As you remember more, older items may be evicted from WM
# They remain in LTM and can be recalled later
```

## Performance Considerations

### Batch Operations

Each `remember()` call is a database operation. For bulk inserts:

```ruby
# Multiple memories
facts = [
  "PostgreSQL supports JSONB",
  "PostgreSQL has excellent indexing",
  "PostgreSQL handles concurrent writes well"
]

facts.each do |fact|
  htm.remember(fact)
end
```

### Content Length

Longer content takes more time to process:

```ruby
# Short text: Fast (~15ms save, ~100ms embedding)
htm.remember("User name is Alice")

# Long text: Slower (~15ms save, ~500ms embedding)
htm.remember("..." * 1000)  # 3000 chars
```

For very long content (>1000 tokens), consider splitting into multiple memories.

## Next Steps

Now that you know how to add memories effectively, learn about:

- [**Search Strategies**](search-strategies.md) - Optimize retrieval with different strategies
- [**Recalling Memories**](recalling-memories.md) - Search and retrieve memories

## Complete Example

```ruby
require 'htm'

htm = HTM.new(robot_name: "Memory Demo")

# Add a fact
htm.remember(
  "Alice Thompson is a senior software engineer specializing in distributed systems"
)

# Add a preference with metadata
htm.remember(
  "Alice prefers Vim for editing and tmux for terminal management",
  metadata: { category: "preference", source: "user-interview" }
)

# Add a decision with context, tags, and metadata
htm.remember(<<~DECISION, tags: ["architecture", "messaging"], metadata: { priority: "high", approved: true, version: 1 })
  Decision: Use RabbitMQ for async job processing

  Rationale:
  - Need reliable message delivery
  - Support for multiple consumer patterns
  - Excellent Ruby client library

  Alternatives:
  - Redis (simpler but less reliable)
  - Kafka (overkill for our scale)
DECISION

# Add implementation code with metadata
htm.remember(<<~RUBY, tags: ["code:ruby", "messaging:rabbitmq"], metadata: { language: "ruby", tested: true })
  require 'bunny'

  connection = Bunny.new(ENV['RABBITMQ_URL'])
  connection.start

  channel = connection.create_channel
  queue = channel.queue('jobs', durable: true)
RUBY

puts "Added memories with relationships and rich metadata"
puts "Stats: #{HTM::Models::Node.count} total nodes"

# Query by metadata
high_priority = htm.recall("decisions", metadata: { priority: "high" })
puts "High priority decisions: #{high_priority.count}"
```
