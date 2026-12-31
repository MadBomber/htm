# Detailed Architecture

This document provides a comprehensive deep dive into HTM's system architecture, component interactions, data flows, database schema, and performance characteristics.

## Table of Contents

- [System Architecture](#system-architecture)
- [Component Diagrams](#component-diagrams)
- [Data Flow Diagrams](#data-flow-diagrams)
- [Memory Lifecycle](#memory-lifecycle)
- [Database Schema](#database-schema)
- [Technology Stack](#technology-stack)
- [Performance Characteristics](#performance-characteristics)
- [Scalability Considerations](#scalability-considerations)

## System Architecture

HTM implements a layered architecture with clear separation of concerns between presentation (API), business logic (memory management), and data access (database).

### Architecture Layers

![HTM Layered Architecture](../assets/images/htm-layered-architecture.svg)

### Component Responsibilities

#### API Layer (HTM class)

- Public interface for all memory operations
- Robot identification and initialization
- Request routing to appropriate subsystems
- Response aggregation and formatting
- Activity logging and statistics

#### Coordination Layer

- **Robot Management**: Registration, activity tracking, metadata
- **Enrichment**: Enqueue embedding, tag, proposition and relationship jobs for new memories; embed search queries
- **Memory Orchestration**: Coordinate between working and long-term memory
- **Context Assembly**: Build LLM context strings from working memory
- **Token Management**: Count tokens and enforce limits

#### Memory Management Layer

##### Working Memory

- **In-Memory Store**: Fast Ruby Hash-based storage
- **Token Budget**: Enforce maximum token limit (default 128K)
- **Eviction Policy**: Least frequently and least recently accessed first
- **Access Tracking**: Access order and access counts
- **Context Assembly**: Three strategies (`:recent`, `:frequent`, `:balanced`)

##### Long-Term Memory

- **Persistence**: Write all memories to PostgreSQL
- **RAG Search**: Vector, full-text and hybrid (RRF) search, filtered by event time, metadata and epistemic status
- **Relationship Management**: Embedding-similarity and entity edges, and history links (`node_links`)
- **Robot Registry**: Track all robots using the system
- **Eviction Marking**: Mark which nodes are in working memory

#### Services Layer

##### Embedding Service

- **Client-Side Generation**: Generate embeddings in Ruby (from `GenerateEmbeddingJob`, and for search queries)
- **Validation**: Reject malformed responses; store at most 2,000 dimensions as `sparsevec`, rejecting vectors with more than 1,000 non-zero values
- **Model Management**: Handle different models per provider
- **Multi-Provider Support**: LM Studio (`:lms`, default), Gemini, Azure, Bedrock and others via RubyLLM

Token counting is separate (`HTM.count_tokens`, Tiktoken). Tag and proposition extraction run through `TagService` and `PropositionService`, which also accept the chat-only providers (`:apfel`, `:claude_code`, `:codex`, `:copilot`).

##### Database Service

- **Connection Pooling**: One process-wide Sequel pool (`HTM::SequelConfig`; `database.pool_size`, `database.statement_timeout`)
- **Query Execution**: Execute parameterized queries safely
- **Transaction Management**: ACID guarantees for operations
- **Migrations**: Sequel migrations in `db/migrate/` (`htm db migrate`)

#### Data Layer

- **PostgreSQL**: Relational storage with ACID guarantees
- **pgvector**: Vector similarity search on `sparsevec` with HNSW
- **pg_trgm**: Fuzzy text matching for search
- **Sequel**: Ruby ORM for database access

## Component Diagrams

### HTM Core Components

![HTM Core Components](../assets/images/htm-core-components.svg)

## Data Flow Diagrams

### Memory Addition Flow

This diagram shows the complete flow of adding a new memory node to HTM. The node is saved first; `GenerateEmbeddingJob`, `GenerateTagsJob` and (when enabled) `GeneratePropositionsJob` and `GenerateEntitiesJob` then enrich it through the configured job backend, and `GenerateEmbeddingJob` enqueues `GenerateRelationshipsJob`.

![Memory Addition Flow](../assets/images/htm-memory-addition-flow.svg)

### Memory Recall Flow

This diagram illustrates the RAG-based retrieval process with **client-side query embeddings**.

!!! info "Architecture Note"
    With client-side generation, query embeddings are generated in Ruby before being passed to SQL for vector similarity search.

![Memory Recall Flow](../assets/images/htm-memory-recall-flow.svg)

### Context Assembly Flow

This diagram shows how working memory assembles context for LLM consumption using different strategies.

![Context Assembly Flow](../assets/images/htm-context-assembly-flow.svg)

## Memory Lifecycle

### Node States

A memory node transitions through several states during its lifetime in HTM:

![Node States](../assets/images/htm-node-states.svg)

### Eviction Process

When working memory reaches its token limit, the eviction process runs to free up space:

![Eviction Process](../assets/images/htm-eviction-process.svg)

## Database Schema

### Entity-Relationship Diagram

![HTM Database Schema](../assets/images/htm-database-schema.svg)

### Table Details

The generated per-table reference lives in [Database Tables](../database/INDEX.md); `db/schema.sql` is the authoritative schema. The tables in summary:

#### nodes

The main table storing all memory nodes with embeddings, metadata, event time and epistemic status.

| Column | Type | Description |
|--------|------|-------------|
| `id` | BIGSERIAL | Primary key |
| `content` | TEXT | Content of the memory |
| `content_hash` | VARCHAR(64) | SHA-256 of the content; unique among the active nodes of a namespace (deduplication) |
| `token_count` | INTEGER | Number of tokens in the content |
| `embedding` | sparsevec(2000) | Embedding for semantic search (no padding) |
| `embedding_dimension` | INTEGER | Real dimension of the embedding |
| `metadata` | JSONB | Arbitrary key-value data |
| `access_count` | INTEGER | How often the node has been recalled |
| `restated_count` | INTEGER | How often the memory was stated: repeats, restating propositions and merged near duplicates (starts at 1) |
| `last_accessed` | TIMESTAMPTZ | Last access timestamp |
| `occurred_at` / `occurred_until` | TIMESTAMPTZ | When the memory happened (never null; defaults to `created_at`) |
| `valid_from` / `valid_until` | TIMESTAMPTZ | When the stated state was true |
| `time_source` | TEXT | Where `occurred_at` came from (`recorded`, `stated`, `inferred`, `derived`, `frontmatter`, `file`) |
| `epistemic_status` | TEXT | `asserted`, `extracted`, `inferred` or `hypothesis` |
| `confidence` | REAL | Optional confidence, 0 to 1 |
| `source_id` / `chunk_position` | BIGINT / INTEGER | File source and chunk order for loaded files |
| `created_at` / `updated_at` | TIMESTAMPTZ | Record timestamps |
| `deleted_at` | TIMESTAMPTZ | Soft delete timestamp (null = active) |

**Indexes:**

- HNSW index on `embedding` (`sparsevec_cosine_ops`; at most 1,000 non-zero values per vector)
- GIN index on `to_tsvector('english', content)` for full-text search
- GiST trigram index on `content` for fuzzy matching (memories of up to 2,000 characters)
- GIN trigram index on `content` for `ILIKE`
- GIN index on `metadata` for `@>` containment queries
- Unique index on `content_hash` where `deleted_at IS NULL`
- B-tree indexes on `created_at`, `updated_at`, `occurred_at`, `valid_until`, `epistemic_status`, `source_id`, `deleted_at`

#### robots

Registry of all robots using the HTM system.

| Column | Type | Description |
|--------|------|-------------|
| `id` | BIGSERIAL | Primary key |
| `name` | TEXT | Robot name |
| `created_at` | TIMESTAMPTZ | Registration timestamp |
| `last_active` | TIMESTAMPTZ | Last activity timestamp |

#### robot_nodes

Which robot remembered which node (the hive mind's attribution), and whether the node is in that robot's working memory.

| Column | Type | Description |
|--------|------|-------------|
| `robot_id` / `node_id` | BIGINT | The robot and the node (unique pair) |
| `first_remembered_at` / `last_remembered_at` | TIMESTAMPTZ | First and latest time the robot remembered it |
| `remember_count` | INTEGER | How many times the robot remembered it |
| `working_memory` | BOOLEAN | Whether the node is in the robot's working memory |
| `deleted_at` | TIMESTAMPTZ | Soft delete timestamp |

#### tags and node_tags

Hierarchical tags (`database:postgresql:extensions`) and the many-to-many link to nodes.

| Table | Columns |
|-------|---------|
| `tags` | `id`, `name` (unique; B-tree pattern and trigram indexes), `created_at`, `deleted_at` |
| `node_tags` | `id`, `node_id`, `tag_id` (unique pair), `created_at`, `deleted_at` |

#### node_relationships

Weighted graph edges between nodes, written by `GenerateRelationshipsJob` from the node's nearest neighbors by embedding (cosine similarity) and from shared entities (Jaccard similarity).

| Column | Type | Description |
|--------|------|-------------|
| `source_id` / `target_id` | BIGINT | The two nodes (both directions are stored) |
| `rel_type` | TEXT | Relationship type (default `related_to`) |
| `origin` | TEXT | How the edge was found (`embedding_similarity`, `entity_cooccurrence` or `explicit`) |
| `weight` | DOUBLE PRECISION | Edge weight, 0.0-1.0 |

#### node_links

Typed history and provenance links, walked by `HTM::Timeline`.

| Column | Type | Description |
|--------|------|-------------|
| `from_node_id` / `to_node_id` | BIGINT | The linked nodes |
| `kind` | TEXT | `supersedes`, `merged_into`, `archived_into`, `derived_from`, `refers_to`, `confirms` or `contradicts` |
| `transition` | TEXT | `removed`, `restored` or `changed` |
| `reason` | TEXT | Why the link was made |
| `robot_id` | BIGINT | Robot that made it |
| `process` / `prior_status` | TEXT | Process that made it and the node's earlier epistemic status |

#### file_sources

Source files loaded into memory: `file_path` (unique), `file_hash`, `mtime`, `file_size`, `frontmatter` (JSONB), `last_synced_at`. Chunk nodes point here through `nodes.source_id`.

#### Other tables

`entities`, `entity_aliases` and `node_entities` (named entities and the nodes that mention them), `profile_entries` (entity profiles) and `recall_logs` (the optional recall log).

## Technology Stack

### Core Technologies

| Technology | Version | Purpose | Why Chosen |
|-----------|---------|---------|------------|
| **Ruby** | 4.0+ | Implementation language | Readable, expressive, mature ecosystem |
| **PostgreSQL** | 17 | Relational database | ACID guarantees, rich extensions, production-proven |
| **pgvector** | 0.7+ (`sparsevec`) | Vector similarity | HNSW indexing, PostgreSQL-native, fast approximate search |
| **pg_trgm** | - | Fuzzy text search | Built-in PostgreSQL extension for trigram matching |

### Ruby Dependencies

Main runtime dependencies (see `htm.gemspec` for the full list):

```ruby
gem 'pg', '>= 1.5.0'                 # PostgreSQL client
gem 'sequel', '>= 5.0'               # ORM, migrations, connection pool
gem 'sequel_pg'                      # Faster Sequel on PostgreSQL
gem 'ruby_llm', '>= 2.2.3', '< 2.3'  # Multi-provider LLM client
gem 'ruby_llm-providers-lms'         # LM Studio (default provider); also -apfel, -claude_code, -codex, -copilot
gem 'tiktoken_ruby'                  # Token counting
gem 'async', '~> 2.0'                # Fiber job backend
gem 'robot_lab', '>= 0.6.2'          # Background robot teams
gem 'myway_config', '>= 0.1.2'       # Layered configuration
gem 'chronic'                        # Natural-language times
```

The `htm` command line and the MCP server, with their `thor` and `fast-mcp` dependencies, are in the separate `htm-cli` gem.

### Embedding Providers

!!! info "Multi-Provider Support via RubyLLM"
    HTM uses RubyLLM for embedding generation, supporting multiple providers. Choose based on your requirements for privacy, cost, and quality. Models with more than 1,000 dimensions are rejected (the `sparsevec` HNSW index allows at most 1,000 non-zero values).

| Provider | Models | Dimensions | Speed | Cost |
|----------|--------|------------|-------|------|
| **LM Studio** (`:lms`, default) | text-embedding-nomic-embed-text-v1.5 | 768 | Fast (local) | Free |
| **Gemini** | text-embedding-004 | 768 | Fast (API) | Varies |
| **Azure** | Embedding deployments of 1,000 dimensions or fewer | Varies | Fast (API) | Enterprise pricing |
| **Bedrock** | Amazon Titan, Cohere | Varies | Fast (API) | AWS pricing |

## Performance Characteristics

### Latency Benchmarks

Based on typical production workloads with 10,000 nodes in long-term memory (client-side embeddings):

!!! info "Performance Characteristics"
    `remember()` saves the node and returns; embedding and tag generation happen in background jobs (with the `:inline` backend, before `remember` returns). Vector and hybrid recall include an HTTP call to the embedding provider for the query.

| Operation | Median | P95 | P99 | Notes |
|-----------|--------|-----|-----|-------|
| `remember()` | 15ms | 30ms | 60ms | Insert; embedding and tags follow in background jobs |
| `recall()` (vector) | 80ms | 140ms | 230ms | Client-side query embedding + vector search |
| `recall()` (fulltext) | 30ms | 60ms | 100ms | GIN index search (no embedding needed) |
| `recall()` (hybrid) | 110ms | 190ms | 330ms | Client-side embedding + hybrid search |
| `HTM::Models::Node.first()` | 5ms | 10ms | 20ms | Simple primary key lookup |
| `working_memory.assemble_context()` | 8ms | 15ms | 25ms | In-memory sort + join |
| `forget()` | 10ms | 20ms | 40ms | Soft delete (UPDATE `deleted_at`) |

!!! tip "Performance Optimization"
    - Use connection pooling (included by default)
    - Add database indexes for common query patterns
    - Consider read replicas for query-heavy workloads
    - Monitor HNSW build time for large embedding tables

### Throughput

| Workload | Throughput | Resource Usage |
|----------|-----------|----------------|
| Add nodes | 500-1000/sec | CPU-bound (embeddings) |
| Vector search | 2000-5000/sec | I/O-bound (database) |
| Full-text search | 5000-10000/sec | I/O-bound (database) |
| Context assembly | 10000+/sec | Memory-bound (working memory) |

### Storage

| Component | Size Estimate | Compression |
|-----------|--------------|-------------|
| Node (text only) | ~1KB average | None |
| Node (with embedding) | ~7KB (768 non-zero values × 8 bytes as `sparsevec`) | TOAST (auto) |
| Indexes | ~2x data size | Minimal |

**Example:** 100,000 nodes with embeddings:

- Raw data: ~700 MB
- With indexes: ~2.1 GB

## Scalability Considerations

### Vertical Scaling Limits

| Resource | Limit | Mitigation |
|----------|-------|------------|
| **Working Memory (RAM)** | ~2GB per robot process | Use smaller `working_memory_size`, evict more aggressively |
| **PostgreSQL Connections** | ~100-200 (default) | Connection pooling, adjust `max_connections` |
| **Embedding API Rate Limits** | Provider-dependent | Implement rate limiting, use local models |
| **HNSW Build Time** | O(n log n) on large tables | Partition tables by timeframe |

### Horizontal Scaling Strategies

#### Multi-Process (Single Host)

- Each robot process has independent working memory
- All processes share single PostgreSQL instance
- Connection pooling prevents connection exhaustion

#### Multi-Host (Distributed)

- **Option 1: Shared Database**
  - All hosts connect to central PostgreSQL
  - Read replicas for query scaling
  - Write operations to primary only

- **Option 2: Sharded Database**
  - Partition by `robot_id` or timeframe
  - Requires coordination for cross-shard queries
  - More complex but scales writes

#### Read Scaling

- Add PostgreSQL read replicas
- Route `recall()` to replicas
- Primary handles writes only
- PostgreSQL native replication support

!!! warning "Consistency Considerations"
    Read replicas may lag primary by seconds. For strong consistency requirements, query primary database.

### Future Scaling Enhancements

1. **Horizontal Partitioning**: Shard `nodes` table by `robot_id` or time ranges
2. **Caching Layer**: Add Redis cache for hot nodes
3. **Vector Database Migration**: Consider specialized vector DB (Pinecone, Weaviate) at massive scale

Redis-backed working memory was considered and rejected ([ADR-010](adrs/010-redis-working-memory-rejected.md)); robot groups share working memory through PostgreSQL LISTEN/NOTIFY instead.

## Related Documentation

- [Architecture Index](index.md) - Architecture overview and component summary
- [Two-Tier Memory System](../robots/two-tier-memory.md) - Working memory and long-term memory deep dive
- [Hive Mind Architecture](../robots/hive-mind.md) - Multi-robot shared memory design
- [API Reference](../api/htm.md) - Complete API documentation
- [Architecture Decision Records](adrs/index.md) - Decision history
