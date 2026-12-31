# Two-Tier Memory System

HTM implements a sophisticated two-tier memory architecture that balances the competing needs of fast access (working memory) and unlimited retention (long-term memory). This document provides a comprehensive deep dive into both tiers, their interactions, and optimization strategies.

## Overview

The two-tier architecture addresses a fundamental challenge in LLM-based applications: LLMs have limited context windows but need to maintain awareness across long conversations spanning days, weeks, or months.

![Two-Tier Memory Architecture](../assets/images/two-tier-memory-architecture.svg)

!!! info "Related ADR"
    See [ADR-002: Two-Tier Memory Architecture](../architecture/adrs/002-two-tier-memory.md) for the complete architectural decision record.

## Working Memory (Hot Tier)

Working memory is a token-limited, in-memory cache for recently and frequently accessed memories. It provides O(1) access times for the LLM's immediate context needs.

### Design Characteristics

| Aspect | Details |
|--------|---------|
| **Purpose** | Immediate context for LLM consumption |
| **Capacity** | Token-limited (default: 128,000 tokens) |
| **Storage** | Ruby Hash: `{ node_id => Entry }`, plus an access-order list |
| **Access Pattern** | Frequent reads, moderate writes |
| **Eviction Policy** | Access frequency + recency (LFU + LRU) |
| **Lifetime** | Process lifetime; `robot_nodes.working_memory` flags persist, and `working_memory.restore(robot_id)` refills a new process |
| **Performance** | O(1) hash lookups, O(n log n) eviction |

### Data Structure

```ruby
class WorkingMemory
  def initialize(max_tokens:)
    @max_tokens = max_tokens
    @store = Store.new    # { key => Entry } plus access order (LRU tracking)
    @mutex = Mutex.new    # every public method is thread-safe
  end

  # Each node is an HTM::WorkingMemory::Entry:
  #   value, token_count, access_count, last_accessed, added_at,
  #   origin (:local, :recall or :sync)
end
```

### Why Token-Limited?

LLMs have finite context windows. Even with 200K token models, managing token budgets is critical:

- **Prevent context overflow**: Ensure working memory fits in LLM context
- **Cost control**: API-based LLMs charge per token
- **Focus attention**: Too much context dilutes LLM focus
- **Performance**: Smaller context = faster LLM inference

!!! tip "Token Budget Strategy"
    Working memory token limit should be **60-70% of LLM context window** to leave room for system prompts, user queries, and LLM responses.

### Working Memory Operations

#### Add Node

```ruby
def add(key, value, token_count:, access_count: 0)
  now = Time.now
  add_entry(key, Entry.new(value:, token_count:, access_count:,
                           last_accessed: now, added_at: now, origin: :local))
end

# Nodes recalled from long-term memory keep their access history
wm.add_entry(row['id'], HTM::WorkingMemory::Entry.recalled(row))
```

The caller checks the budget first (`has_space?`, then `evict_to_make_space`); `add` itself does not evict.

**Time Complexity:** O(1) amortized (eviction is O(n log n) when triggered)

#### Check Space

```ruby
wm.has_space?(token_count)   # current tokens + token_count <= max_tokens
wm.token_count               # tokens held now
wm.node_count                # nodes held now
wm.utilization_percentage    # e.g. 42.5
```

There is no per-key lookup: the LLM reads working memory through `assemble_context`.

**Time Complexity:** O(n) (token totals are summed on demand)

#### Remove Node

```ruby
# WorkingMemory#remove delegates to Store#delete under the mutex
def delete(key)
  @access_order.delete(key)
  @entries.delete(key)
end
```

**Time Complexity:** O(1) for hash, O(n) for access_order

### Eviction Strategy

When a node does not fit, HTM evicts nodes ranked by how often and how recently they were used (LFU + LRU). Evicted nodes leave working memory only; they stay in long-term memory, and their `robot_nodes.working_memory` flag is cleared.

#### Eviction Algorithm

```ruby
# HTM::WorkingMemory::Store#evict (WorkingMemory#evict_to_make_space)
#   score   = Math.log(1 + access_count) + recency
#   recency = 1.0 / (1 + hours since last_accessed (else added_at))
# Entries are ranked by score, lowest first, and taken from the front until
# their tokens reach needed_tokens. Returns [{ key:, value: }, ...].
evicted = htm.working_memory.evict_to_make_space(5_000)
```

`HTM` calls this itself before a recalled or remembered node joins working memory (`has_space?`, then `evict_to_make_space`), and clears the evicted nodes' `robot_nodes.working_memory` flags.

#### Eviction Priority

Nodes are evicted in this order:

1. **Rarely accessed, untouched for a long time** (e.g., access_count: 0, last accessed 5 days ago)
2. **Rarely accessed, recently touched** (e.g., access_count: 0, last accessed 1 hour ago)
3. **Often accessed, untouched for a long time** (e.g., access_count: 20, last accessed 5 days ago)
4. **Often accessed, recently touched** (e.g., access_count: 20, last accessed 1 hour ago) ← **Kept longest**

![Eviction Priority](../assets/images/eviction-priority.svg)

!!! tip "Access Counts Matter"
    `access_count` is the node's long-term `access_count`, which grows each time a search returns it. Memories that keep being recalled stay in working memory; tags and metadata do not affect eviction.

!!! info "Related ADR"
    See [ADR-007: Working Memory Eviction Strategy](../architecture/adrs/007-eviction-strategy.md) for detailed rationale and alternatives considered.

### Context Assembly Strategies

Working memory provides three strategies for assembling context strings for LLM consumption:

#### 1. Recent (`:recent`)

Sort by access order, most recently added or recalled first.

```ruby
# HTM::WorkingMemory::Store
when :recent then @access_order.reverse.filter_map { [it, @entries[it]] if @entries.key?(it) }
```

**Best For:**

- Conversational continuity
- Chat interfaces
- Following current discussion thread
- Debugging sessions

**Example Use Case:**

```ruby
# User having back-and-forth coding conversation
context = htm.working_memory.assemble_context(strategy: :recent, max_tokens: 8000)
# Recent messages prioritized for coherent conversation flow
```

#### 2. Frequent (`:frequent`)

Sort by access count, most accessed first.

**Best For:**

- Strategic planning
- Architectural decisions
- Summarization tasks
- Key facts retrieval

**Example Use Case:**

```ruby
# LLM helping with architectural review
context = htm.working_memory.assemble_context(strategy: :frequent)
# Most frequently accessed decisions and facts prioritized
```

#### 3. Balanced (`:balanced`)

Frequency weighted by time decay: `log(1 + access_count) * (1.0 / (1 + hours_since_last_access))`

```ruby
# HTM::WorkingMemory::Entry
def balanced_rank(now) = -(Math.log(1 + frequency) * recency(now))

# HTM::WorkingMemory::Store
when :balanced then @entries.sort_by { |_key, entry| entry.balanced_rank(now) }
```

**Decay Function:**

- **Just accessed (0 hours):** `log(1 + access_count) * 1.0` (full weight)
- **1 hour ago:** `log(1 + access_count) * 0.5` (half weight)
- **3 hours ago:** `log(1 + access_count) * 0.25` (quarter weight)
- **24 hours ago:** `log(1 + access_count) * 0.04` (4% weight)

A node that has never been accessed (`access_count` 0) scores 0 whatever its age.

**Best For:**

- General-purpose LLM interactions
- Mixed conversational + strategic tasks
- Default strategy when unsure

**Example Use Case:**

```ruby
# Code helper assisting with debugging and design
context = htm.working_memory.assemble_context(strategy: :balanced)
# Recent debugging context + important architectural decisions
```

![Balanced Strategy: Decay Over Time](../assets/images/balanced-strategy-decay.svg)

`strategy:` is required. `assemble_context` takes nodes in strategy order until the next one would exceed `max_tokens` (default: the working memory's limit), joins them with blank lines, and prefixes each with how it is known and when (`[stated 2026-02-01]`, `[inferred from #87, ...]`; see [Epistemic Status](../guides/epistemic-status.md)) and, for a node retired since it joined, a note saying what replaced it.

!!! info "Related ADR"
    See [ADR-006: Context Assembly Strategies](../architecture/adrs/006-context-assembly.md) for detailed strategy analysis.

### Performance Characteristics

| Operation | Time Complexity | Typical Latency |
|-----------|----------------|-----------------|
| Add node | O(1) amortized | < 1ms |
| Eviction (when needed) | O(n log n) | < 10ms (for 200 nodes) |
| Context assembly | O(n log n) | < 10ms (for 200 nodes) |
| Check space | O(n) | < 1ms |

**Memory Usage:**

- Empty working memory: ~1KB
- 100 nodes (avg 500 tokens each): ~50KB metadata + node content
- 200 nodes (128K tokens): ~2-5MB total (including Ruby overhead)

## Long-Term Memory (Cold Tier)

Long-term memory provides unlimited, durable storage for all memories with advanced retrieval capabilities using RAG (Retrieval-Augmented Generation) patterns.

### Design Characteristics

| Aspect | Details |
|--------|---------|
| **Purpose** | Permanent knowledge base |
| **Capacity** | Effectively unlimited |
| **Storage** | PostgreSQL 14+ (17 recommended) with pgvector and pg_trgm, through Sequel |
| **Access Pattern** | RAG-based retrieval (semantic + temporal) |
| **Retention** | Permanent; `forget` soft-deletes, permanent deletion needs confirmation |
| **Lifetime** | Forever (survives process restarts) |
| **Performance** | O(log n) with B-tree, GIN and HNSW indexes |

### Database Schema (Simplified)

```sql
CREATE TABLE nodes (
  id BIGSERIAL PRIMARY KEY,
  content TEXT NOT NULL,
  content_hash VARCHAR(64),             -- unique among the active nodes of a namespace
  token_count INTEGER,
  access_count INTEGER NOT NULL DEFAULT 0,
  last_accessed TIMESTAMPTZ,
  metadata JSONB NOT NULL DEFAULT '{}',
  source_id BIGINT REFERENCES file_sources(id),
  chunk_position INTEGER,
  embedding sparsevec(2000),            -- non-zero values only
  embedding_dimension INTEGER,
  occurred_at TIMESTAMPTZ NOT NULL,     -- event time (see Event Time guide)
  occurred_until TIMESTAMPTZ,
  valid_from TIMESTAMPTZ,
  valid_until TIMESTAMPTZ,
  time_source TEXT NOT NULL DEFAULT 'recorded',
  epistemic_status TEXT NOT NULL DEFAULT 'asserted',
  confidence REAL,
  deleted_at TIMESTAMPTZ,
  created_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP,
  updated_at TIMESTAMPTZ DEFAULT CURRENT_TIMESTAMP
);

-- HNSW index for vector similarity (at most 1,000 non-zero values per embedding)
CREATE INDEX idx_nodes_embedding ON nodes
  USING hnsw (embedding sparsevec_cosine_ops)
  WITH (m = 16, ef_construction = 64);

-- Full-text search
CREATE INDEX idx_nodes_content_gin ON nodes
  USING gin(to_tsvector('english', content));

-- Fuzzy matching
CREATE INDEX idx_nodes_content_trgm ON nodes
  USING gin(content gin_trgm_ops);
```

See `db/schema.sql` for the full schema.

### Why PostgreSQL?

**PostgreSQL provides:**

- ACID guarantees for data integrity
- Rich ecosystem and tooling
- pgvector for vector similarity search
- Full-text search with GIN indexes and pg_trgm for fuzzy matching
- Soft delete support via `deleted_at` column
- JSONB metadata with GIN index for flexible filtering
- Mature, production-proven

!!! info "Related ADR"
    See [ADR-001: Use PostgreSQL for Storage](../architecture/adrs/001-postgresql-timescaledb.md) for complete rationale.

### Long-Term Memory Operations

#### Add Node

```ruby
# High-level API (recommended)
node_id = htm.remember("PostgreSQL is great for vector search",
                       tags: ["database:postgresql"],
                       metadata: { source: "docs" })
```

**Time Complexity:** O(log n) with B-tree and HNSW indexes

#### Retrieve by ID

```ruby
# Direct model lookup
node = HTM::Models::Node.first(id: node_id)
```

**Time Complexity:** O(log n) primary key lookup (soft-deleted nodes need `HTM::Models::Node.with_deleted`)

#### Vector Search

```ruby
# HTM::LongTermMemory#search (called by recall(strategy: :vector))
ltm.search(query: "database optimization", limit: 20,
           embedding_service: HTM,
           filters: HTM::SearchFilters.none)
```

It embeds the query, then orders active nodes that have an embedding by cosine distance (`embedding <=> query`), applying the filters' timeframe (event time by default), metadata, `as_of` and status conditions. Results are cached, and each returned node's `access_count` is incremented.

**Time Complexity:** O(log n) with HNSW approximate nearest neighbor

#### Hybrid Search (Vector + Full-Text + Tags + Entities)

`search_hybrid(query:, limit:, embedding_service:, candidate_limit: nil, filters:)` runs up to four independent searches over the whole corpus (vector nearest neighbours, full-text, tags matching the query, and entities the query names) and fuses them with Reciprocal Rank Fusion in one SQL statement:

```text
score(node) = Σ 1 / (60 + rank)   over each search that found the node
```

No search filters another, so a node that is semantically close but shares no keyword, tag or entity is still found. Nodes found by more than one search rank higher.

!!! info "Related ADR"
    See [ADR-005: RAG-Based Retrieval with Hybrid Search](../architecture/adrs/005-rag-retrieval.md) for search strategy details.

### RAG-Based Retrieval

HTM uses Retrieval-Augmented Generation patterns to find relevant memories:

#### Search Strategies

##### 1. Vector Search (`:vector`)

Pure semantic similarity using cosine distance between embeddings.

**Best For:**

- Conceptual similarity
- Finding related ideas
- Semantic matching across paraphrases

**Example:**

```ruby
# Query: "database optimization"
# Finds: "PostgreSQL index tuning", "query performance", "EXPLAIN ANALYZE"
memories = htm.recall("database optimization", timeframe: "last month", strategy: :vector)
```

##### 2. Full-Text Search (`:fulltext`)

Keyword-based matching using PostgreSQL GIN indexes.

**Best For:**

- Exact word matching (stemmed, in any order; not phrases)
- Keyword search
- Code snippets
- Proper nouns

**Example:**

```ruby
# Query: "TimescaleDB compression"
# Finds exact matches for "TimescaleDB" and "compression"
memories = htm.recall("TimescaleDB compression", timeframe: "last week", strategy: :fulltext)
```

##### 3. Hybrid Search (`:hybrid`) - **Recommended**

Combines vector, full-text, tag and entity rankings with RRF scoring.

**Best For:**

- General-purpose retrieval
- Balanced precision and recall
- Most use cases

**Example:**

```ruby
# Combines semantic similarity AND keyword matching
memories = htm.recall("PostgreSQL performance", timeframe: "last month", strategy: :hybrid)
```

### Performance Characteristics

| Operation | Time Complexity | Typical Latency | Notes |
|-----------|----------------|-----------------|-------|
| Add node | O(log n) | 20-50ms | Includes index updates |
| Retrieve by key | O(log n) | 5-10ms | Unique index lookup |
| Vector search | O(log n) | 50-100ms | HNSW approximate |
| Full-text search | O(log n) | 20-40ms | GIN index |
| Hybrid search | O(log n) | 80-150ms | All searches + RRF merge |
| Delete node | O(log n) | 10-30ms | Cascading deletes |

**Storage Efficiency:**

With PostgreSQL TOAST compression:

- Text node: ~1KB (minimal overhead)
- Node with embedding: ~7KB (768-dim `sparsevec`: a 4-byte index and a 4-byte float per non-zero value)
- 100,000 nodes: ~700MB typical storage

## Memory Flow: Add → Evict → Recall

### Complete Flow Diagram

![Complete Memory Flow](../assets/images/htm-complete-memory-flow.svg)

### Example: Adding 5000-Token Memory to Full Working Memory

```ruby
# Initial state
wm = htm.working_memory
[wm.token_count, wm.max_tokens, wm.utilization_percentage, wm.node_count]
# => [127_500, 128_000, 99.61, 85]

# Add large memory
htm.remember(large_documentation)

# HTM:
# 1. Stores the node in long-term memory (PostgreSQL: ~15ms)
# 2. Enqueues background jobs for its embedding, tags and propositions
# 3. Checks working memory space: 5000 + 127500 > 128000 (no space!)
# 4. Evicts the least used, longest untouched nodes until 5000+ tokens are freed
#    and clears their robot_nodes.working_memory flags
# 5. Adds the new memory to working memory

# New state
[wm.token_count, wm.node_count]
# => [127_500 or less, 83]  # Lost 3 nodes, gained 1

# Evicted nodes still in long-term memory!
# Retrieve via recall with the original content
evicted_results = htm.recall("old_debug_log", strategy: :fulltext)  # Still works
```

## Context Assembly Strategies in Detail

### Strategy Comparison

| Strategy | Sort Key | Best Use Case | Typical Output |
|----------|----------|---------------|----------------|
| **Recent** | Access order (newest first) | Conversations, debugging | Recent 5-10 messages |
| **Frequent** | Access count (highest first) | Planning, decisions | Top 10 most accessed facts |
| **Balanced** | `log(1 + access_count) / (1 + hours)` | General assistant | Mix of recent + frequent |

### Code Examples

#### Recent Strategy

```ruby
# Assemble context from most recent memories
context = htm.working_memory.assemble_context(strategy: :recent, max_tokens: 8000)

# Typical output (recent conversation):
# """
# [stated 2026-02-01] User: Tell me about its history.
#
# [stated 2026-02-01] Assistant: The capital of France is Paris.
#
# [stated 2026-02-01] User: What's the capital of France?
# ...
# """
```

#### Frequent Strategy

```ruby
# Assemble context from most frequently accessed memories
context = htm.working_memory.assemble_context(strategy: :frequent, max_tokens: 4000)

# Typical output (critical facts):
# """
# [stated 2026-01-29] Decision: Use PostgreSQL for storage
#
# [stated 2026-01-12] User preference: Always use debug_me over puts
#
# [stated 2026-01-10] Architecture: Two-tier memory system
# ...
# """
```

#### Balanced Strategy

```ruby
# Assemble context with time decay
context = htm.working_memory.assemble_context(strategy: :balanced)

# Typical output (hybrid):
# """
# [stated 2026-02-01] Recent debugging: ValueError in embedding service
#
# [stated 2026-02-01] Current task: Implementing RAG search
#
# [stated 2026-01-29] Critical decision: PostgreSQL chosen
# ...
# """
```

## Performance Optimization

### Working Memory Optimization

#### 1. Tune Token Limit

```ruby
# For shorter context windows (e.g., GPT-3.5 with 16K tokens)
htm = HTM.new(working_memory_size: 8_000)  # Leave room for prompt + response

# For longer context windows (e.g., Claude 3 with 200K tokens)
htm = HTM.new(working_memory_size: 128_000)  # Default
```

#### 2. Keep Important Memories in Use

Eviction and the `:frequent` and `:balanced` strategies rank by `access_count` and last access, which grow as searches return a node. Tags, metadata and epistemic status do not change a node's place in working memory, so recalling a memory is what keeps it warm:

```ruby
# Recalled memories join working memory with their long-term access counts
htm.recall("user preferences", strategy: :hybrid, limit: 5)
```

#### 3. Use Appropriate Context Strategy

```ruby
# For chat: recent strategy
chat_context = htm.working_memory.assemble_context(strategy: :recent, max_tokens: 8000)

# For planning: frequent strategy
planning_context = htm.working_memory.assemble_context(strategy: :frequent, max_tokens: 4000)

# For general: balanced strategy
general_context = htm.working_memory.assemble_context(strategy: :balanced)
```

### Long-Term Memory Optimization

#### 1. Partial Indexes and VACUUM

```sql
-- HTM already creates partial indexes for active (non-deleted) nodes,
-- such as idx_nodes_not_deleted_created_at
SELECT indexname FROM pg_indexes
  WHERE tablename = 'nodes' AND indexdef LIKE '%deleted_at IS NULL%';

-- Periodically VACUUM to reclaim space from permanently deleted rows
-- (soft-deleted rows stay in the table until they are purged)
VACUUM ANALYZE nodes;
```

#### 2. Use Appropriate Search Strategy

```ruby
# For exact matches: full-text
exact_matches = htm.recall("PostgreSQL", timeframe: "last week", strategy: :fulltext)

# For semantic similarity: vector
similar_concepts = htm.recall("database performance", timeframe: "last month", strategy: :vector)

# For best results: hybrid (recall defaults to :fulltext)
best_results = htm.recall("PostgreSQL performance", timeframe: "last month", strategy: :hybrid)
```

#### 3. Index Tuning

```sql
-- Monitor HNSW build time
SELECT pg_size_pretty(pg_relation_size('idx_nodes_embedding')) AS index_size;

-- Rebuild HNSW index if needed
REINDEX INDEX CONCURRENTLY idx_nodes_embedding;

-- Analyze query plans
EXPLAIN ANALYZE
SELECT * FROM nodes
WHERE occurred_at > NOW() - INTERVAL '7 days'
  AND embedding <=> '{...}/2000'::sparsevec < 0.5
ORDER BY embedding <=> '{...}/2000'::sparsevec
LIMIT 20;
```

## Related Documentation

- [Architecture Index](../architecture/index.md) - System overview and component summary
- [Architecture Overview](../architecture/overview.md) - Detailed architecture and data flows
- [Hive Mind Architecture](hive-mind.md) - Multi-robot shared memory
- [ADR-002: Two-Tier Memory Architecture](../architecture/adrs/002-two-tier-memory.md)
- [ADR-006: Context Assembly Strategies](../architecture/adrs/006-context-assembly.md)
- [ADR-007: Working Memory Eviction Strategy](../architecture/adrs/007-eviction-strategy.md)
