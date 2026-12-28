# LongTermMemory Class

PostgreSQL-backed permanent memory storage with RAG-based retrieval.

## Overview

`HTM::LongTermMemory` provides durable storage for all memory nodes with advanced search capabilities:

- **Vector similarity search** - Semantic understanding via embeddings
- **Full-text search** - Fast keyword and phrase matching
- **Hybrid search** - Fulltext, vector and tag rankings merged by Reciprocal Rank Fusion (RRF)
- **Content deduplication** - SHA-256 based node deduplication
- **Query result caching** - TTL LRU cache for search results
- **Hierarchical tagging** - Colon-separated tag namespaces

## Initialization

### `new(config, **options)` {: #new }

Create a new long-term memory instance.

```ruby
HTM::LongTermMemory.new(
  config,
  cache_size: 1000,
  cache_ttl: 300
)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `config` | Hash | *required* | PostgreSQL connection configuration (kept for reference; queries use the process-wide `HTM.db` connection) |
| `cache_size` | Integer | `1000` | LRU cache size (0 to disable) |
| `cache_ttl` | Integer | `300` | Cache TTL in seconds |

Pool size and statement timeout are process-wide settings (`database.pool_size`, `database.statement_timeout`), applied by `HTM::SequelConfig` to every pooled connection.

#### Configuration Hash

```ruby
{
  host: "hostname",
  port: 5432,
  dbname: "database_name",
  user: "username",
  password: "password",
  sslmode: "require"
}
```

#### Examples

```ruby
# From environment variable
config = HTM::Database.default_config
ltm = HTM::LongTermMemory.new(config)

# With custom cache settings
ltm = HTM::LongTermMemory.new(
  config,
  cache_size: 5000,
  cache_ttl: 600
)

# Disable caching
ltm = HTM::LongTermMemory.new(config, cache_size: 0)
```

---

## Public Methods

### `add(**params)` {: #add }

Add a node to long-term memory with content deduplication.

```ruby
add(
  content:,
  robot_id:,
  token_count: 0,
  embedding: nil,
  metadata: {},
  event_time: {},
  epistemic_status: 'asserted',
  confidence: nil
)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `content` | String | *required* | Node content |
| `token_count` | Integer | `0` | Token count |
| `robot_id` | Integer | *required* | Robot identifier |
| `embedding` | Array\<Float\>, nil | `nil` | Pre-generated embedding vector |
| `metadata` | Hash | `{}` | JSONB metadata for a new node |
| `event_time` | Hash | `{}` | Event-time columns for a new node: `occurred_at:`, `occurred_until:`, `valid_from:`, `valid_until:`, `time_source:` (see `HTM::EventTime.for_content`) |
| `epistemic_status` | String | `'asserted'` | How the content is known (`asserted`, `extracted`, `inferred`, `hypothesis`) |
| `confidence` | Float, nil | `nil` | Confidence from 0 to 1 |

`metadata`, `event_time`, `epistemic_status` and `confidence` apply to a new node only; they are ignored when the content is already stored.

#### Returns

- `Hash` - `{ node_id:, is_new:, robot_node: }`

#### Raises

- `ArgumentError` - `metadata` is not a Hash

#### Content Deduplication

When `add()` is called:

1. A SHA-256 hash of the content is computed
2. If an active node with the same hash exists, or a soft-deleted one that was plainly forgotten (not retired by a supersede, merge or archive link), it is reused (a forgotten node is restored):
   - Links the robot to the existing node (or increments `remember_count`)
   - Returns `is_new: false`
3. Otherwise:
   - Creates a new node
   - Links the robot to it
   - Returns `is_new: true`

#### Examples

```ruby
# Add new content
result = ltm.add(
  content: "PostgreSQL is our primary database",
  token_count: 8,
  robot_id: 1
)
# => { node_id: 123, is_new: true, robot_node: <RobotNode> }

# Add duplicate content (different robot)
result = ltm.add(
  content: "PostgreSQL is our primary database",
  token_count: 8,
  robot_id: 2
)
# => { node_id: 123, is_new: false, robot_node: <RobotNode> }
# Same node_id, robot_node tracks this robot's remember_count

# With pre-generated embedding
result = ltm.add(
  content: "Vector search is powerful",
  token_count: 5,
  robot_id: 1,
  embedding: [0.1, 0.2, 0.3, ...]  # Stored as sparsevec(2000), no padding
)
```

---

### `retrieve(node_id)` {: #retrieve }

Retrieve a node by its database ID.

```ruby
retrieve(node_id)
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `node_id` | Integer | Node database ID |

#### Returns

- `Hash` - Node columns with String keys, if found
- `nil` - If the node doesn't exist or is soft-deleted

#### Side Effects

- Increments `access_count`
- Updates `last_accessed` timestamp

#### Examples

```ruby
node = ltm.retrieve(123)

if node
  puts node['content']
  puts "Accessed #{node['access_count']} times"
  puts "Created: #{node['created_at']}"
else
  puts "Node not found"
end
```

---

### `exists?(node_id)` {: #exists }

Check if a node exists.

```ruby
exists?(node_id)
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `node_id` | Integer | Node database ID |

#### Returns

- `Boolean` - True if an active (not soft-deleted) node has this ID

#### Examples

```ruby
if ltm.exists?(123)
  ltm.delete(123)
end
```

---

### `delete(node_id)` {: #delete }

Delete a node permanently, with the propositions extracted from it that nothing else supports.

```ruby
delete(node_id)
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `node_id` | Integer | Node database ID |

#### Side Effects

- Deletes the node with this ID, active or soft-deleted, from the database (does nothing for an unknown ID)
- Deletes its [propositions](../guides/propositions.md#forgetting-a-memory) unless another active memory yields them or they were also remembered directly
- Cascades to robot_nodes, node_tags, node_links and node_relationships
- Invalidates cached search results

#### Warning

Deletion is **permanent** and cannot be undone. Use `HTM#forget` for proper confirmation flow.

---

### `forget(node_ids)`, `forget_permanently(node_ids)` {: #forget }

Forget nodes and the propositions extracted from them that nothing else supports. `forget` soft-deletes them; `forget_permanently` deletes the rows, also those already soft-deleted, without asking for confirmation. `HTM#forget` and `HTM#forget_content` call them.

```ruby
forget(node_ids)
forget_permanently(node_ids)
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `node_ids` | Array\<Integer\> | Nodes to forget |

#### Returns

- `HTM::Forgetting::Forgotten` - `named` (the given nodes removed), `propositions` (those that went with them) and `all`

#### Side Effects

- Runs in one transaction, in about a dozen statements however many nodes and propositions there are
- Clears cached results

---

### `search(**params)` {: #search }

Vector similarity search using embeddings.

```ruby
search(
  query:,
  limit:,
  embedding_service:,
  filters: HTM::SearchFilters.none,
  explain: nil,
  offset: 0
)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `query` | String | *required* | Search query text |
| `limit` | Integer | *required* | Maximum results (clamped to 1..1000) |
| `embedding_service` | Object | *required* | Responds to `embed(text)`; `HTM` itself works |
| `filters` | HTM::SearchFilters | `HTM::SearchFilters.none` | Timeframe, metadata, time axis, `as_of`, statuses, minimum confidence and entities (see [Search Filters](#search-filters)) |
| `explain` | Boolean | `nil` | `true` adds `"explain"` to each node: its rank and similarity in this search (see [Explaining a Search](#explaining-a-search)) |

#### Returns

- `Array<Hash>` - Active nodes with an embedding, sorted by similarity (highest first); `[]` if the embedding service returns no embedding

Access is tracked (`access_count`, `last_accessed`) for every returned node, once per call, also when the result comes from the query cache; `updated_at` is left alone.

#### Hash Structure

```ruby
{
  "id" => 123,
  "content" => "content...",
  "access_count" => 5,
  "created_at" => 2025-01-15 10:30:00 -0600,
  "occurred_at" => 2025-01-15 10:30:00 -0600,
  "token_count" => 50,
  "similarity" => 0.8745  # 1 - cosine distance, higher = more similar
}
```

#### Examples

```ruby
filters = HTM::SearchFilters.build(timeframe: (Time.now - 7*24*3600)..Time.now)

results = ltm.search(
  query: "database performance optimization",
  limit: 20,
  embedding_service: HTM,
  filters: filters
)

results.each do |node|
  puts "[#{node['similarity']}] #{node['content']}"
end
```

---

### `search_fulltext(**params)` {: #search_fulltext }

Full-text search using PostgreSQL's text search (`tsvector`), with trigram similarity (`pg_trgm`, threshold 0.1) as a fuzzy fallback for nodes the `tsvector` search misses, used when its matches do not fill `limit`. Equal scores come newest first.

```ruby
search_fulltext(
  query:,
  limit:,
  filters: HTM::SearchFilters.none,
  explain: nil,
  offset: 0
)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `query` | String | *required* | Search query |
| `limit` | Integer | *required* | Maximum results (clamped to 1..1000) |
| `filters` | HTM::SearchFilters | `HTM::SearchFilters.none` | See [Search Filters](#search-filters) |
| `explain` | Boolean | `nil` | `true` adds `"explain"` to each node: its rank and text score in this search (see [Explaining a Search](#explaining-a-search)) |

#### Returns

- `Array<Hash>` - Matching nodes sorted by rank (highest first); access is tracked for each

#### Hash Structure

```ruby
{
  "id" => 123,
  "content" => "...",
  "access_count" => 5,
  "created_at" => ...,
  "occurred_at" => ...,
  "token_count" => 50,
  "rank" => 1.0607,          # tsvector matches score 1.0 + ts_rank; trigram matches their similarity
  "match_type" => "tsvector" # or "trigram"
}
```

#### Examples

```ruby
results = ltm.search_fulltext(
  query: "PostgreSQL connection pooling",
  limit: 10,
  filters: HTM::SearchFilters.build(timeframe: (Time.now - 30*24*3600)..Time.now)
)
```

---

### `search_hybrid(**params)` {: #search_hybrid }

Hybrid search: fulltext, tag, vector and entity searches run independently over all active nodes, and their rankings are merged with Reciprocal Rank Fusion.

```ruby
search_hybrid(
  query:,
  limit:,
  embedding_service:,
  candidate_limit: 100,
  filters: HTM::SearchFilters.none,
  explain: nil,
  reranker: HTM::LongTermMemory::Reranker::FusedOrder,
  sources: nil,
  offset: 0
)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `query` | String | *required* | Search query |
| `limit` | Integer | *required* | Maximum final results (clamped to 1..1000) |
| `embedding_service` | Object | *required* | Responds to `embed(text)`; `HTM` itself works |
| `candidate_limit` | Integer | `100` | Base candidates per search; fulltext, tag, vector and entity each take `candidate_limit × 3` from all nodes before RRF fusion |
| `filters` | HTM::SearchFilters | `HTM::SearchFilters.none` | See [Search Filters](#search-filters) |
| `explain` | Boolean | `nil` | `true` adds `"explain"` to each node: its rank and raw score in each search that found it, and its RRF score (see [Explaining a Search](#explaining-a-search)) |
| `reranker` | Object | `Reranker::FusedOrder` | `HTM::LongTermMemory::Reranker.configured` [reranks](../guides/search-strategies.md#reranking) the fused candidates before the limit; the default keeps their order. `HTM#recall` passes the configured one unless told otherwise |
| `sources` | Array\<Symbol\> | `nil` | The searches to fuse, in place of what `search.disabled_sources` leaves |

#### Returns

- `Array<Hash>` - Matching nodes sorted by `rrf_score` (highest first), or by `rerank_score` with a reranker; access is tracked for each

#### Hash Structure

```ruby
{
  "id" => 123,
  "content" => "...",
  "access_count" => 5,
  "created_at" => ...,
  "occurred_at" => ...,
  "token_count" => 50,
  "rrf_score" => 0.0489,        # Σ 1/(60 + rank) over the searches that found it
  "sources" => ["vector", "fulltext", "tags"],  # the searches that found it
  "vector_rank" => 1,           # nil when that search did not find it
  "fulltext_rank" => 2,
  "tag_rank" => 1,
  "entity_rank" => nil,
  "similarity" => 0.87,         # vector similarity (0.0 when not found by vector)
  "text_rank" => 1.06,          # fulltext score (0.0 when not found by fulltext)
  "matched_tags" => ["database:postgresql"],
  "entity_matches" => 0,        # entities of the query the node mentions
  "tag_depth_score" => 1.0      # how many levels of the query's tags matched (0.0-1.0)
}
```

#### Strategy

1. **Extract query tags**: `HTM::TagService` (an LLM call) extracts tags from the query; they are matched against stored tags (see `query_tag_matches`)
2. **Gather candidates**: fulltext (tsvector + trigram), tag and vector (nearest neighbours) candidates, each from the whole corpus
3. **Rank each list** on its own score
4. **Fuse**: `rrf_score = Σ 1/(60 + rank)`; a node found by several searches ranks higher

Without a usable query embedding the vector search is left out; without matching tags the tag search is left out.

#### Examples

```ruby
results = ltm.search_hybrid(
  query: "PostgreSQL performance",
  limit: 15,
  embedding_service: HTM,
  filters: HTM::SearchFilters.build(timeframe: (Time.now - 30*24*3600)..Time.now)
)

results.each do |node|
  puts node['content']
  puts "  RRF score: #{node['rrf_score']} (found by #{node['sources'].join(', ')})"
  puts "  Similarity: #{node['similarity']}"
  puts "  Matched tags: #{node['matched_tags'].join(', ')}"
end
```

---

### Explaining a Search {: #explaining-a-search }

`search`, `search_fulltext`, `search_hybrid` and `search_with_relevance` take `explain: true`, which adds an `"explain"` hash to each node (built by `HTM::LongTermMemory::SearchExplanation`):

```ruby
{
  "strategy"    => "hybrid",             # "hybrid", "vector" or "fulltext"
  "searches"    => {                     # one entry for each search that found the node
    "fulltext" => { "rank" => 3, "score" => 1.06, "score_name" => "text_rank", "rrf_term" => 0.015873 },
    "tags"     => { "rank" => 1, "score" => 2, "score_name" => "tag_match_count",
                    "matched_tags" => ["database", "database:postgresql"], "rrf_term" => 0.016393 },
    "vector"   => { "rank" => 2, "score" => 0.87, "score_name" => "similarity", "rrf_term" => 0.016129 },
    "entities" => { "rank" => 1, "score" => 2, "score_name" => "entity_matches", "rrf_term" => 0.016393 }
  },
  "rrf_score"   => 0.064788,             # nil when one search ran alone
  "adjustments" => []                    # [{ "stage" => "relevance", "score" => 7.2 }] from search_with_relevance
}
```

- The hybrid entries are built from `HybridSearch::RrfSql::SOURCES`, so a search added there is explained without a change to the explain code. An entry's `score` is what the source's ranked CTE carries for the node (`ranked_column`), named by the column it is ranked on (`order`); a list counts as its size and is kept under its own name.
- A search that ran alone (`search`, `search_fulltext`) gives one entry: the node's position in the results and its raw score, with no `rrf_term`.
- `adjustments` lists the stages that scored the nodes again after the search, in order. `search_with_relevance` is the only one today; a later stage (reranking) appends its own `{ "stage" =>, "score" => }`.
- The hash is built after the query cache from columns the search already returns: it runs no query, and the cached rows are not changed. Without `explain` the rows are exactly as before.

### Search Filters {: #search-filters }

Every search takes an `HTM::SearchFilters`, built with keyword options (all optional):

```ruby
HTM::SearchFilters.build(
  timeframe: nil,       # nil, Range or Array<Range> of Times (already normalized; see HTM::Timeframe.normalize)
  metadata: {},         # every key must match; an Array means one of its values
  time_axis: :event,    # :event (occurred_at/occurred_until span overlaps the range) or :recorded (created_at)
  as_of: nil,           # Time: COALESCE(valid_from, occurred_at) <= as_of and valid_until NULL or later
  statuses: nil,        # epistemic statuses to keep
  min_confidence: nil,  # an unrated node counts as 1.0
  entity: nil,          # name, alias, id or HTM::Models::Entity the node must mention
  entities: nil,        # several such entities
  entity_match: :any,   # :any or :all of the entities
  entity_type: nil,     # entity type(s) the node must mention
  tags: [],             # tags the node must have, or have one under
  tag_match: :any,      # :any or :all of the tags
  distinct: nil,        # metadata key that tells documents apart: one node per document, documents counted
  now: nil,             # Time: what search_with_relevance and search_by_tags measure ages from (nil: the current time)
  not_after: nil        # Time: latest time, on the time axis, a node may have
)

HTM::SearchFilters.none  # keeps every active node
```

`filters.without(:tags)` (or `:entities`, `:entity_type`, `:time`) and `filters.without_metadata(key)` give a copy with one filter off.

`HTM#recall` builds one from its arguments: `recall(now:)` sets `now`, and `not_after` too unless an explicit timeframe is given. Both are part of the query cache key, to the microsecond.

---

### `browse(filters:, limit: 20, offset: 0, explain: nil)` {: #browse }

The nodes that pass the filters, latest first on their time axis, without a query. `limit` is at most 1,000. [`HTM#recall`](htm.md#recall) uses it when it has no topic.

`offset`, here and in `search`, `search_fulltext` and `search_hybrid`, is the number of results to skip. See [Paging](../guides/recalling-memories.md#paging).

---

### `count_facets(matching, facets: [], except: [], ids: nil, embedding_service: HTM)` {: #count_facets }

Counts the nodes a search matches, in all and by value, with one SQL statement. `matching` is an `HTM::LongTermMemory::Matching` (`query:`, `strategy:`, `sources:`, `min_similarity:`, `filters:`), and `facets` a list from `HTM::LongTermMemory::Facets`. [`HTM#facets`](htm.md#facets) builds both from its options and describes the answer. With `distinct` in the filters it counts documents.

---

### `unobserved { }` {: #unobserved }

Runs the block's searches without recording access to the nodes they return. `recall(observe: false)` runs in it.

---

### `find_query_matching_tags(query)` {: #find_query_matching_tags }

Find tags that match terms in the query.

```ruby
find_query_matching_tags(query)
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `query` | String | Search query |

#### Returns

- `Array<String>` - Matching stored tag names (`[]` for a blank query)

`query_tag_matches(query)` returns both lists: `{ extracted: [...], matched: [...] }`.

#### How It Works

1. Extracts hierarchical tags from the query with `HTM::TagService` (an LLM call), using popular stored tags as ontology context
2. Matches stored tags in one query: exact names, parent paths of the extracted tags, tags with an extracted level at any depth, then trigram similarity on the levels
3. Returns the matching tag names

#### Examples

```ruby
# Query: "PostgreSQL database optimization"
# Might return: ["database:postgresql", "database:optimization", "database:sql"]

matching_tags = ltm.find_query_matching_tags("PostgreSQL database")
# => ["database:postgresql", "database:postgresql:extensions"]
```

---

### `add_tag(node_id:, tag:)` {: #add_tag }

Add a tag to a node.

```ruby
add_tag(node_id:, tag:)
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `node_id` | Integer | Node database ID |
| `tag` | String | Tag name |

Creates the tag when it does not exist and links it to the node; an existing link is ignored. Ancestors are not linked: a node tagged `database:postgresql` is found under `database` by prefix (`nodes_by_topic`, `search_by_tags`).

#### Examples

```ruby
ltm.add_tag(node_id: 123, tag: "database:postgresql")
ltm.add_tag(node_id: 123, tag: "architecture:decision")
```

---

### `get_node_tags(node_id)` {: #get_node_tags }

Get tags for a specific node.

```ruby
get_node_tags(node_id)
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `node_id` | Integer | Node database ID |

#### Returns

- `Array<String>` - Tag names

#### Examples

```ruby
tags = ltm.get_node_tags(123)
# => ["database:postgresql", "architecture:decision"]
```

---

### `node_topics(node_id)` {: #node_topics }

Returns the node's tag names sorted by name (like `get_node_tags`, which returns them unsorted and `[]` on a database error).

```ruby
node_topics(node_id)
```

---

### `nodes_by_topic(topic_path, exact:, fuzzy:, min_similarity:, limit:)` {: #nodes_by_topic }

Retrieve nodes by tag/topic.

```ruby
nodes_by_topic(topic_path, exact: nil, fuzzy: nil, min_similarity: 0.3, limit: 50)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `topic_path` | String | *required* | Topic hierarchy path |
| `exact` | Boolean | `nil` | Only the exact tag name (takes precedence over `fuzzy`) |
| `fuzzy` | Boolean | `nil` | Trigram similarity on tag names (typo-tolerant) |
| `min_similarity` | Float | `0.3` | Minimum similarity in fuzzy mode |
| `limit` | Integer | `50` | Maximum results (clamped to 1..1000) |

With neither `exact` nor `fuzzy`, the topic matches by prefix (`database` matches `database:postgresql`).

#### Returns

- `Array<Hash>` - Node columns (String keys), newest first

#### Examples

```ruby
# Prefix match (default) - finds all database-related nodes
nodes = ltm.nodes_by_topic("database")

# Exact match - only nodes tagged with exactly "database:postgresql"
nodes = ltm.nodes_by_topic("database:postgresql", exact: true)
```

---

### `search_by_tags(**params)` {: #search_by_tags }

Search nodes by tags with relevance scoring.

```ruby
search_by_tags(
  tags:,
  match: :any,
  filters: HTM::SearchFilters.none,
  limit: 20
)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `tags` | Array\<String\> | *required* | Tags to search for |
| `match` | Symbol | `:any` | `:any` (a node carries at least one tag) or `:all` (every tag) |
| `filters` | HTM::SearchFilters | `HTM::SearchFilters.none` | See [Search Filters](#search-filters) |
| `limit` | Integer | `20` | Maximum results |

#### Returns

- `Array<Hash>` - Nodes (`id`, `content`, `access_count`, `created_at`, `occurred_at`, `token_count`) plus `relevance` (0-10) and `tags`, sorted by relevance; `[]` for empty `tags`

#### Examples

```ruby
# Match ANY tag
nodes = ltm.search_by_tags(tags: ["database", "api"])

# Match ALL tags
nodes = ltm.search_by_tags(
  tags: ["database:postgresql", "architecture"],
  match: :all
)

# With timeframe
nodes = ltm.search_by_tags(
  tags: ["security"],
  filters: HTM::SearchFilters.build(timeframe: (Time.now - 7*24*3600)..Time.now)
)
```

---

### `search_with_relevance(**params)` {: #search_with_relevance }

Search with a composite relevance score. `HTM#recall(with_relevance: true)` uses it.

```ruby
search_with_relevance(
  query: nil,
  query_tags: [],
  limit: 20,
  embedding_service: nil,
  filters: HTM::SearchFilters.none,
  explain: nil
)
```

Candidates (`limit × 2`) come from vector search when both `query` and `embedding_service` are given, from full-text search with only a `query`, else the newest nodes on the filters' time axis. Each is scored:

```ruby
relevance = (semantic × relevance_semantic_weight + tag × relevance_tag_weight +
             recency × relevance_recency_weight + access × relevance_access_weight +
             restated × relevance_restated_weight) × 10   # clamped to 0..10
```

with the weights and the recency half-life from `HTM.configuration`. Recency is measured from `filters.now`, else from the current time; a node from after that moment counts as brand-new. The restated score is `log(restated_count) / log(32)`, capped at 1. Tag score is the hierarchical Jaccard similarity of `query_tags` and the node's tags. Returns the top `limit` nodes, each with `relevance` and `tags`, highest relevance first.

---

### `popular_tags(limit:, timeframe:)` {: #popular_tags }

Get most frequently used tags.

```ruby
popular_tags(limit: 20, timeframe: nil)
```

#### Returns

- `Array<Hash>` - `[{ name: "tag_name", usage_count: 42 }, ...]`

#### Examples

```ruby
top_tags = ltm.popular_tags(limit: 10)
top_tags.each do |tag|
  puts "#{tag[:name]}: #{tag[:usage_count]} nodes"
end
```

---

### `topic_relationships(min_shared_nodes:, limit:)` {: #topic_relationships }

Get tag co-occurrence relationships.

```ruby
topic_relationships(min_shared_nodes: 2, limit: 50)
```

#### Returns

- `Array<Hash>` - `[{ "topic1" => ..., "topic2" => ..., "shared_nodes" => ... }, ...]` (string keys)

#### Examples

```ruby
related = ltm.topic_relationships(min_shared_nodes: 3)
related.each do |r|
  puts "#{r['topic1']} <-> #{r['topic2']}: #{r['shared_nodes']} shared"
end
```

---

### `register_robot(robot_name)` {: #register_robot }

Register a robot in the system.

```ruby
register_robot(robot_name)
```

#### Returns

- `Integer` - Robot ID

#### Examples

```ruby
robot_id = ltm.register_robot("Code Assistant")
```

---

### `update_robot_activity(robot_id)` {: #update_robot_activity }

Update robot's last activity timestamp.

```ruby
update_robot_activity(robot_id)
```

---

### `mark_evicted(robot_id:, node_ids:)` {: #mark_evicted }

Mark nodes as evicted from a robot's working memory (sets `robot_nodes.working_memory` to false).

```ruby
mark_evicted(robot_id:, node_ids:)
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `robot_id` | Integer | Robot whose working memory evicted them |
| `node_ids` | Array\<Integer\> | Node IDs to mark |

---

### `track_access(node_ids)` {: #track_access }

Track access for multiple nodes (bulk update).

```ruby
track_access(node_ids)
```

Updates `access_count` and `last_accessed` for all specified nodes.

---

### `stats()` {: #stats }

Get comprehensive memory statistics.

```ruby
stats()
```

#### Returns

```ruby
{
  total_nodes: 1234,        # active (not soft-deleted) nodes
  nodes_by_robot: { 1 => 500, 2 => 734 },
  total_tags: 890,
  oldest_memory: Time,
  newest_memory: Time,
  active_robots: 3,         # all registered robots
  robot_activity: [{ id:, name:, last_active: }, ...],
  database_size: 12345678,  # bytes
  cache: {                  # Only if cache enabled
    hits: 150,
    misses: 50,
    hit_rate: 75.0,         # percent
    size: 200
  }
}
```

---

### `clear_cache!()` {: #clear_cache }

Drop every cached query result. `HTM` calls it after a soft delete, restore or purge.

---

## Database Schema

### Tables Used

#### `nodes`

Primary memory storage:

- `id` - bigint identity primary key
- `content` - TEXT (the memory content)
- `content_hash` - VARCHAR(64) (SHA-256 for deduplication; unique among the active nodes of a namespace)
- `access_count` - INTEGER (retrieval count)
- `restated_count` - INTEGER (how often the memory was stated; starts at 1)
- `token_count` - INTEGER
- `embedding` - sparsevec(2000)
- `embedding_dimension` - INTEGER
- `metadata` - JSONB
- `source_id`, `chunk_position` - file source and chunk order for loaded files
- `occurred_at`, `occurred_until`, `valid_from`, `valid_until` - TIMESTAMPTZ (event time and validity)
- `time_source` - TEXT
- `epistemic_status` - TEXT, `confidence` - REAL
- `created_at`, `updated_at`, `last_accessed`, `deleted_at` - TIMESTAMPTZ

#### `robot_nodes`

Robot-node associations (many-to-many):

- `id` - bigint identity primary key
- `robot_id` - BIGINT FK
- `node_id` - BIGINT FK
- `first_remembered_at`, `last_remembered_at` - TIMESTAMPTZ
- `remember_count` - INTEGER
- `working_memory` - BOOLEAN (node is in this robot's working memory)
- `created_at`, `updated_at`, `deleted_at` - TIMESTAMPTZ

#### `tags`

Hierarchical tag registry:

- `id` - bigint identity primary key
- `name` - TEXT (colon-separated hierarchy)
- `created_at`, `deleted_at` - TIMESTAMPTZ

#### `node_tags`

Node-tag associations (many-to-many):

- `id` - bigint identity primary key
- `node_id` - BIGINT FK
- `tag_id` - BIGINT FK
- `created_at`, `deleted_at` - TIMESTAMPTZ

---

## Performance Considerations

### Query Caching

Search results are cached in an LRU cache with TTL, keyed by query, limit and filters:

```ruby
# Check cache stats
stats = ltm.stats
puts "Cache hit rate: #{stats[:cache][:hit_rate]}%"
```

Cached search results are invalidated when:
- A new node is added or a forgotten node is restored by `add`
- A node is deleted
- `clear_cache!` is called (by `HTM#forget`, `#restore`, `#purge_deleted`, ...)
- A background job finishes, since it may have stored an embedding, tags or entities a search uses

An invalidation reaches the caches of every `HTM` instance in the process, and the result of a search that was already running is not used again. Other processes are not told: a web process sees what a Sidekiq worker or another application stored once its own entries expire (`cache_ttl`, 5 minutes by default).

### Indexing

Automatic indexes:

- `content_hash` - partial UNIQUE index (active nodes) for deduplication
- `embedding` - HNSW index (`sparsevec_cosine_ops`) for vector search
- `content` - GIN indexes for fulltext search and `ILIKE`, GiST index for trigram search
- `metadata` - GIN index
- `created_at`, `occurred_at` - B-tree for time-range queries
- `robot_nodes` and `node_tags` - Indexes on foreign keys

### Query Optimization

```ruby
# Time-limited searches
ltm.search_fulltext(query: "...", limit: 20,
                    filters: HTM::SearchFilters.build(timeframe: (Time.now - 7*24*3600)..Time.now))

# Reasonable limits
ltm.search_fulltext(query: "...", limit: 20)
```

---

## Error Handling

### Sequel::DatabaseError

Queries run on the process-wide Sequel connection (`HTM.db`); connection and query failures raise `Sequel::DatabaseError` subclasses (for example `Sequel::DatabaseConnectionError`).

### Best Practices

```ruby
# Check existence before operations
if ltm.exists?(node_id)
  ltm.delete(node_id)
end

# Use HTM#forget: a recoverable soft delete by default,
# permanent only with confirmation
htm.forget(node_id)
htm.forget(node_id, soft: false, confirm: :confirmed)
```

---

## See Also

- [HTM API](htm.md) - Main class that uses LongTermMemory
- [WorkingMemory API](working-memory.md) - Token-limited active context
- [Database Schema](../development/schema.md) - Full schema documentation
