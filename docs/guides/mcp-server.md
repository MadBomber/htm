# MCP Server Guide

HTM includes a Model Context Protocol (MCP) server that exposes memory capabilities to AI assistants. This enables tools like Claude Desktop, Claude Code, and AIA to store, recall, and manage memories through a standardized protocol.

## Overview

The MCP server (`htm mcp`, in `bin/htm`) uses [FastMCP](https://github.com/yjacket/fast-mcp) to expose HTM's memory operations as MCP tools and resources. Any MCP-compatible client can connect to the server and use HTM's memory capabilities.

### Key Features

- **Session-based robot identity**: Each client session has its own robot identity; `set_robot` reloads that robot's working memory
- **Full HTM API access**: Remember, recall (timeframe, metadata and relevance filters), forget, restore, purge, and node-level tag editing
- **Working memory**: Assemble an LLM context string, clear it, or restore it from a previous session
- **Named entities**: List, search and report on the people, organizations, places, products and events memories mention; recall by entity; merge duplicates
- **Tag analysis**: Popular tags, co-occurring tags, tag search, and the tag tree as text, Mermaid or SVG
- **File loading**: Load, inspect, sync and unload markdown files
- **Propositions and relationships**: Extract atomic facts; follow the node relationship graph
- **Maintenance**: Robot-team status and one-shot runs, plus catch-up enrichment (embeddings, tags, entities, propositions)
- **Resource access**: Statistics, configuration, loaded files, tag hierarchy, entities, and recent memories
- **Robot Groups (High-Availability)**: Coordinate multiple robots with shared working memory, failover, transfer and real-time sync

Tool names are snake_case (`set_robot`, `recall`, `load_file`, ...). Tools that only read are marked read-only and tools that delete are marked destructive (MCP tool annotations), so clients can ask before running them. Every tool returns JSON with `success: true`, or `success: false` and an `error` message.

## Prerequisites

Before using the MCP server, ensure you have:

1. **HTM installed and configured**
   ```bash
   gem install htm
   ```

2. **PostgreSQL database set up**
   ```bash
   export HTM_DATABASE__URL="postgresql://user@localhost:5432/htm_development"
   htm db create
   htm db setup
   ```

3. **LLM provider configured** (for embeddings and tag extraction)

   **Option A: LM Studio (default for local development)**

   Install LM Studio from [lmstudio.ai](https://lmstudio.ai) (it ships the `lms` CLI), then:
   ```bash
   lms get nomic-embed-text-v1.5
   lms get google/gemma-3-4b
   lms server start          # serves http://localhost:1234/v1
   ```

   **Option B: Cloud providers** (OpenAI, Anthropic, etc.)
   ```bash
   export HTM_PROVIDERS__OPENAI__API_KEY="sk-..."
   # Configure via HTM.configure or environment variables
   ```

## Starting the Server

The MCP server uses STDIO transport which is compatible with most MCP clients. When you do a `gem install htm`, the `htm` executable is placed on your $PATH; `htm mcp` starts the server.

```bash
htm mcp
htm mcp --config my_htm.yml    # with a YAML config file (start from `htm config`)
```

Running `htm` with no arguments prints the help; it does not start the server. MCP clients launch `htm mcp` themselves (see [Client Configuration](#client-configuration)).

The server logs to STDERR to avoid corrupting the JSON-RPC protocol on STDOUT.

## Managing HTM from the Command Line

The same `htm` executable manages the database, enrichment, loaded files, robot teams and tags. See the [Command Line reference](cli.md) for every command.

| Command | Description |
|---------|-------------|
| `htm mcp` | Start the MCP server |
| `htm db setup` | Initialize database schema and run migrations |
| `htm db verify` | Verify the database connection and pgvector |
| `htm db status` | Show applied and pending migrations |
| `htm db stats` | Show record counts, top robots and top tag categories |
| `htm enrich process_all` | Catch up on missing embeddings, tags and propositions |
| `htm config` | Print the default configuration (YAML) |
| `htm env` | List the environment variables that configure HTM |
| `htm version` | Show HTM version |
| `htm help [COMMAND]` | Describe the commands, or one command |

### First-Time Setup

```bash
# Set your database URL
export HTM_DATABASE__URL="postgresql://user@localhost:5432/htm_development"

# Create and initialize the database
htm db create
htm db setup

# Verify everything is working
htm db verify

# Check memory statistics
htm db stats
```

## Tools Reference

### set_robot

Set the robot identity for this session. **Call this first** to establish your robot name. The robot's working memory from earlier sessions is reloaded (as many nodes as fit the token budget).

**Parameters:**
- `name` (String, required): The robot name (will be created if it doesn't exist)

**Returns:**
```json
{
  "success": true,
  "robot_id": 5,
  "robot_name": "my-assistant",
  "node_count": 12,
  "working_memory_nodes": 8,
  "message": "Robot 'my-assistant' is now active for this session"
}
```

**Example usage:**
```
Set robot name to "research-bot"
```

---

### get_robot

Get information about the current robot for this session.

**Parameters:** None

**Returns:**
```json
{
  "success": true,
  "robot_id": 5,
  "robot_name": "my-assistant",
  "initialized": true,
  "memory_summary": {
    "total_nodes": 150,
    "in_working_memory": 25,
    "with_embeddings": 148
  }
}
```

---

### get_working_memory

Get all working memory contents for the current robot. Use this to restore a previous session.

**Parameters:** None

**Returns:**
```json
{
  "success": true,
  "robot_id": 5,
  "robot_name": "my-assistant",
  "count": 3,
  "working_memory": [
    {
      "id": 123,
      "content": "User prefers dark mode",
      "tags": ["user:preference", "ui"],
      "remember_count": 5,
      "last_remembered_at": "2024-01-15T10:30:00Z",
      "created_at": "2024-01-10T08:00:00Z"
    }
  ]
}
```

---

### remember

Store information in HTM long-term memory with optional tags.

**Parameters:**
- `content` (String, required): The content to remember
- `tags` (Array<String>, optional): Tags for categorization (e.g., `["database:postgresql", "config"]`)
- `metadata` (Hash, optional): Key-value metadata pairs
- `occurred_at` (String, optional): When it happened (ISO8601 or natural language). Default: a time the content states, else now
- `occurred_until` (String, optional): When it stopped happening, for a span
- `valid_from`, `valid_until` (String, optional): When the stated state was true
- `supersedes` (Array<Integer>, optional): Memories this one replaces. They are retired in the same transaction (soft-deleted, `valid_until` ended) and stay in its [timeline](timeline.md)
- `reason` (String, optional): Why the superseded memories are wrong now
- `transition` (String, optional): The kind of change: `"removed"`, `"restored"` or `"changed"`
- `status` (String, optional): How it is known (its [epistemic status](epistemic-status.md)): `"asserted"` (default; stated directly), `"extracted"` (copied from a source), `"inferred"` (concluded from other memories) or `"hypothesis"`
- `confidence` (Float, optional): Confidence in it, 0.0 to 1.0 (default: unrated)
- `evidence` (Array<Integer>, optional): Memories it rests on; each is linked `derived_from`
- `entities` (Array<Hash>, optional): The [entities](entities.md) it mentions, each `{ "name": ..., "type": ... }` with an optional `surface_text` (how the content writes the name, e.g. `"Dr. Chen"`). The type must be a configured entity type. They are linked before the tool returns, whether or not `entity.enabled` is on; an unknown name becomes a new entity

**Returns:**
```json
{
  "success": true,
  "node_id": 456,
  "robot_id": 5,
  "robot_name": "my-assistant",
  "superseded": [],
  "content": "PostgreSQL uses pgvector for similarity search",
  "epistemic_status": "asserted",
  "confidence": null,
  "evidence": [],
  "tags": ["database:postgresql", "vector-search"],
  "entities": [{ "id": 31, "name": "PostgreSQL", "type": "product" }],
  "occurred_at": "2024-01-15T14:30:00Z",
  "time_source": "recorded",
  "created_at": "2024-01-15T14:30:00Z"
}
```

`entities` holds the node's entities when the tool returns: the ones given, since extraction adds its own later in the background.

**Example usage:**
```
Remember that the user prefers Ruby over Python for scripting tasks
```

---

### recall

Search and retrieve memories from HTM using semantic, full-text, or hybrid search.

**Parameters:**
- `query` (String, required): Search query (natural language or keywords)
- `limit` (Integer, optional): Maximum results (default: 10)
- `strategy` (String, optional): Search strategy - `"vector"`, `"fulltext"`, or `"hybrid"` (default: `"hybrid"`)
- `timeframe` (String, optional): Time filter. `"auto"` extracts it from the query ("what did we decide last week"); natural language (`"today"`, `"yesterday"`, `"last week"`, `"this month"`, `"since monday"`) is parsed by `HTM::Timeframe`; `"2024-01-01..2024-01-31"` is an ISO8601 range through the whole end day; a lone ISO8601 date is that whole day (the same as `HTM#recall`)
- `metadata` (Hash, optional): Only memories whose metadata contains these pairs (JSONB `@>`)
- `time_axis` (String, optional): What `timeframe` reads: `"event"` (default: when the memory happened) or `"recorded"` (when it was stored)
- `as_of` (String, optional): Only memories whose state was true at this time
- `query_tags` (Array<String>, optional): Tags that boost relevance (with `with_relevance`)
- `with_relevance` (Boolean, optional): Rank by HTM's composite relevance score (semantic, tag, recency and access) (default: false)
- `include_history` (Boolean, optional): Follow each result with the earlier states it replaced. Every result gets a `status` (`current`, `superseded`, `merged`, `archived`), and each earlier state gets a `history_note` such as `"(superseded by #41 on 2026-03-03, changed: moved)"` (default: false)
- `status` (Array<String>, optional): Only memories with these epistemic statuses (`["asserted", "extracted"]` keeps direct evidence only)
- `min_confidence` (Float, optional): Only memories at least this confident (an unrated memory counts as 1.0)
- `entity` (String, optional): Only memories mentioning this [entity](entities.md): its name, an alias, or its id as digits
- `entities` (Array<String>, optional): Only memories mentioning these entities; combined with `entity`
- `entity_match` (String, optional): `"any"` (default) or `"all"` of the entities
- `entity_type` (String, optional): Only memories mentioning an entity of this type; several separated by commas (`"person,organization"`). A type that is neither configured nor the type of a stored entity is an error

An unknown entity is not an error: nothing matches. Every result carries `entities` (`[{ "id", "name", "type" }]`, the canonical entity of each mention), `epistemic_status`, `evidence` (ids it rests on) and `conflicts` (ids it was found to contradict), plus `confidence` when the memory is rated. `score` is the strategy's own score (RRF score for hybrid, cosine similarity for vector, rank for fulltext); `relevance` is added with `with_relevance`. Fields without a value (`occurred_until`, `confidence`, `relevance`, `status`, `history_note`) are left out. Found memories join the robot's working memory.

**Returns:**
```json
{
  "success": true,
  "query": "database decisions",
  "strategy": "hybrid",
  "robot_name": "my-assistant",
  "count": 3,
  "results": [
    {
      "id": 123,
      "content": "Decided to use PostgreSQL for vector search",
      "tags": ["database:postgresql", "decision"],
      "entities": [{ "id": 31, "name": "PostgreSQL", "type": "product" }],
      "metadata": {},
      "occurred_at": "2024-01-08T00:00:00Z",
      "created_at": "2024-01-10T08:00:00Z",
      "score": 0.0328,
      "epistemic_status": "asserted",
      "evidence": [],
      "conflicts": []
    }
  ]
}
```

**Example usage:**
```
Recall what we discussed about database architecture last week
```

---

### forget

Soft-delete a memory from HTM (can be restored later), or delete it permanently.

**Parameters:**
- `node_id` (Integer, required): The ID of the node to forget
- `permanent` (Boolean, optional): Delete permanently (default: false)
- `confirm` (String, optional): Must be `"confirmed"` when `permanent` is true

**Returns:**
```json
{
  "success": true,
  "node_id": 123,
  "robot_name": "my-assistant",
  "permanent": false,
  "message": "Memory soft-deleted. Use restore to recover."
}
```

---

### restore

Restore a soft-deleted memory.

**Parameters:**
- `node_id` (Integer, required): The ID of the node to restore

**Returns:**
```json
{
  "success": true,
  "node_id": 123,
  "robot_name": "my-assistant",
  "message": "Memory restored successfully"
}
```

---

### list_tags

List all tags in HTM, optionally filtered by prefix.

**Parameters:**
- `prefix` (String, optional): Filter tags by prefix (e.g., `"database"` returns `"database:postgresql"`, etc.)

**Returns:**
```json
{
  "success": true,
  "prefix": "database",
  "count": 5,
  "tags": [
    { "name": "database", "node_count": 15 },
    { "name": "database:postgresql", "node_count": 10 },
    { "name": "database:postgresql:extensions", "node_count": 3 }
  ]
}
```

---

### search_tags

Search for tags using fuzzy matching (typo-tolerant). Use this when you're unsure of exact tag names.

**Parameters:**
- `query` (String, required): Search query (can contain typos, e.g., `"postgrsql"` finds `"database:postgresql"`)
- `limit` (Integer, optional): Maximum results (default: 20)
- `min_similarity` (Float, optional): Minimum similarity threshold 0.0-1.0 (default: 0.3, lower = more fuzzy)

**Returns:**
```json
{
  "success": true,
  "query": "postgrsql",
  "min_similarity": 0.3,
  "count": 2,
  "tags": [
    { "name": "database:postgresql", "similarity": 0.857, "node_count": 10 },
    { "name": "database:postgresql:extensions", "similarity": 0.714, "node_count": 3 }
  ]
}
```

---

### find_by_topic

Find memory nodes by topic/tag with optional fuzzy matching for typo tolerance. Content is truncated to about 200 characters.

**Parameters:**
- `topic` (String, required): Topic or tag to search for
- `fuzzy` (Boolean, optional): Enable fuzzy matching for typo tolerance (default: false)
- `exact` (Boolean, optional): Require exact tag match (default: false, uses prefix matching)
- `limit` (Integer, optional): Maximum results (default: 20)
- `min_similarity` (Float, optional): Minimum similarity for fuzzy mode (default: 0.3)

**Returns:**
```json
{
  "success": true,
  "topic": "database:postgresql",
  "fuzzy": false,
  "exact": false,
  "count": 5,
  "results": [
    {
      "id": 123,
      "content": "PostgreSQL uses pgvector for similarity search...",
      "tags": ["database:postgresql", "vector-search"],
      "occurred_at": "2024-01-10T08:00:00Z",
      "created_at": "2024-01-10T08:00:00Z"
    }
  ]
}
```

---

### stats

Get statistics about HTM memory: nodes, enrichment coverage, tags, robots, loaded files, relationships, and this session's working memory.

**Parameters:** None

**Returns:**
```json
{
  "success": true,
  "current_robot": {
    "name": "my-assistant",
    "id": 5,
    "memory_summary": { "total_nodes": 150, "in_working_memory": 25, "with_embeddings": 148 },
    "working_memory": { "nodes": 25, "tokens": 1830, "max_tokens": 128000, "utilization": 1.43 }
  },
  "statistics": {
    "nodes": {
      "active": 500,
      "deleted": 20,
      "with_embeddings": 495,
      "without_embeddings": 5,
      "with_tags": 480,
      "without_tags": 20,
      "propositions": 60
    },
    "tags": { "total": 75 },
    "robots": { "total": 3 },
    "files": { "total": 4, "chunks": 38 },
    "relationships": { "total": 1200 }
  }
}
```

## Node and Working Memory Tools

### get_node

Get one memory in full, as `{ "success": true, "node": { ... } }`: content, tags, entities, metadata, event time (`occurred_at`, `occurred_until`, `valid_from`, `valid_until`, `time_source`), token and access counts, timestamps, embedding status (`embedding_dimension`, `has_embedding`; not the vector), proposition flag, `source_id`, `chunk_position` and `source_file`. Finds soft-deleted nodes too. It also returns `status` (`current`, `superseded`, `merged`, `archived` or `deleted`) and `links`, the node's `node_links` rows (`kind`, `from`, `to`, `transition`, `reason`, `process`, `prior_status`, `robot_id`, `created_at`), plus `epistemic_status`, `confidence`, `evidence` and `conflicts` (see [Epistemic Status](epistemic-status.md)).

**Parameters:**
- `node_id` (Integer, required)

---

### timeline

Show how a memory changed over time: every state it went through, including the superseded, merged and archived states that `recall` leaves out, plus each change between them, oldest first. See [Memory Timelines](timeline.md).

**Parameters:**
- `query` (String) or `node_id` (Integer): what to show. A `node_id` may be any state in the history. A `query` is searched, and the histories of its top matches are returned (one per distinct history)
- `entity` (String): instead of `query` or `node_id`, an [entity](entities.md) (name, alias or id). The answer is one history of the entity's latest 200 active memories and the states they replaced, in time order; `strategy` and `limit` do not apply. The answer's `entity` is then `{ "id", "name", "type" }`
- `entity_type` (String, optional): The entity's type, for a name that entities of several types share
- `strategy` (String, optional): Search strategy for `query`: `"fulltext"` (default), `"vector"` or `"hybrid"`
- `limit` (Integer, optional): Matches to seed histories from (default: 5)
- `max_depth` (Integer, optional): Links to follow at most (default: 25)

**Returns:**
```json
{
  "success": true,
  "subject": "where does Alice live",
  "entity": null,
  "count": 1,
  "histories": [
    {
      "node_ids": [40, 41],
      "entries": [
        { "type": "state", "node_id": 40, "status": "superseded", "content": "Alice lives in Paris", "at": "2025-01-01T00:00:00Z", "...": "..." },
        { "type": "transition", "kind": "supersedes", "transition": "changed", "node_id": 41, "replaces": 40,
          "reason": "moved", "at": "2026-03-03T00:00:00Z", "robot_id": 5 },
        { "type": "state", "node_id": 41, "status": "current", "content": "Alice lives in Berlin", "at": "2026-03-03T00:00:00Z", "...": "..." }
      ]
    }
  ]
}
```

---

### confirm

Confirm a memory: upgrade an inferred memory or hypothesis (or an extracted fact) to `asserted` on the strength of other memories. Each evidence memory gets a `confirms` link to it that keeps the prior status. See [Epistemic Status](epistemic-status.md#confirming-a-memory).

**Parameters:**
- `node_id` (Integer, required): The memory to confirm
- `evidence` (Array<Integer>, required): Memories that confirm it (at least one)
- `reason` (String, optional): Why the evidence settles it
- `confidence` (Float, optional): Its new confidence, 0.0 to 1.0

**Returns:** `{ "success": true, "node_id": 88, "epistemic_status": "asserted", "prior_status": "inferred", "confidence": 0.95, "evidence": [91] }`

---

### first_mention

Find when something was first mentioned and whether memory can establish it. Direct evidence is a memory stated or extracted from a source, with a known event time. Inferred memories, hypotheses and dates read from text are indirect. See [Epistemic Status](epistemic-status.md#first-mention).

**Parameters:**
- `query` (String, required): What was mentioned
- `strategy` (String, optional): `"fulltext"` (default), `"vector"` or `"hybrid"`
- `limit` (Integer, optional): Matches to judge (default: 50)
- `timeframe` (String, optional): Only memories from this time (as for `recall`)

**Returns:**
```json
{
  "success": true,
  "topic": "Alice moved to Berlin",
  "established": false,
  "earliest_direct": { "node_id": 90, "content": "...", "epistemic_status": "asserted", "confidence": null,
                       "at": "2026-03-01T00:00:00Z", "time_source": "stated", "evidence": [] },
  "earlier_indirect": [{ "node_id": 88, "epistemic_status": "inferred", "at": "2026-02-02T00:00:00Z", "evidence": [87], "...": "..." }],
  "earliest_known": "2026-02-02T00:00:00Z",
  "matches": 3
}
```

The answer also has `entity`. It is `{ "id", "name", "type" }` when the whole query is the name or an alias of exactly one known entity; `matches` then counts the memories mentioning it under any name and `strategy` is unused. Otherwise it is `null`.

---

### forget_content

Forget every memory whose content contains the text (case-insensitive).

**Parameters:**
- `content` (String, required): Text to look for
- `permanent` (Boolean, optional): Delete permanently (default: false)
- `confirm` (String, optional): Must be `"confirmed"` when `permanent` is true

**Returns:** `{ "success": true, "content": "scratch", "permanent": false, "count": 2, "node_ids": [12, 40] }`

---

### list_deleted

List soft-deleted memories, newest deletions first, with `deleted_at`.

**Parameters:**
- `limit` (Integer, optional): default 20

**Returns:** `{ "success": true, "count": 1, "nodes": [{ "id": 12, "content": "...", "tags": [], "occurred_at": "...", "created_at": "...", "deleted_at": "..." }] }`

---

### purge_deleted

Permanently delete memories soft-deleted before a cutoff.

**Parameters:**
- `older_than_days` (Integer, optional): default 30
- `older_than` (String, optional): ISO8601 cutoff; overrides `older_than_days`
- `confirm` (String, required): Must be `"confirmed"`

**Returns:** `{ "success": true, "older_than": "2026-11-05T10:00:00-06:00", "purged": 4 }`

---

### clear_working_memory

Clear the current robot's working memory. Memories stay in long-term memory.

**Parameters:** None

**Returns:** `{ "success": true, "robot_id": 5, "robot_name": "my-assistant", "cleared": 8 }` (`cleared` is the number of working-memory entries released)

---

### assemble_context

Assemble the robot's working memory into one context string for an LLM prompt.

**Parameters:**
- `strategy` (String, optional): `"recent"`, `"frequent"` or `"balanced"` (default)
- `max_tokens` (Integer, optional): Token budget (default: the working memory size)

**Returns:** `{ "success": true, "strategy": "balanced", "node_count": 12, "token_count": 1830, "context": "..." }`

Each node in `context` is prefixed with how it is known and when (e.g. `[stated 2026-11-21]`); see [Context Assembly](context-assembly.md).

---

### tag_node / untag_node

`tag_node` adds tags to a node (`node_id`, `tags`); parents are created too, so `a:b:c` also adds `a` and `a:b`. `untag_node` removes one exact tag (`node_id`, `tag`), leaving its parent and child tags alone. Both return `node_id` and the node's `tags`; `untag_node` also returns `removed`.

---

### related_nodes

Follow the node relationship graph (edges weighted by embedding similarity or shared entities), strongest first.

**Parameters:**
- `node_id` (Integer, required)
- `limit` (Integer, optional): default 10
- `min_weight` (Float, optional): 0.0-1.0, default 0.0

**Returns:** `{ "success": true, "node_id": 42, "count": 3, "related": [{ "id": 57, "content": "...", "tags": [...], "occurred_at": "...", "created_at": "...", "weight": 0.75, "rel_type": "...", "origin": "..." }] }`

---

### extract_propositions

Break text into atomic, self-contained facts with the configured proposition model.

**Parameters:**
- `text` (String, required)
- `remember` (Boolean, optional): Store each proposition as a memory with epistemic status `extracted` (default: false)

**Returns:** `{ "success": true, "count": 3, "propositions": ["..."], "node_ids": [] }`

---

### list_robots

List the robots sharing memory (the hive mind), most recently active first, with node counts.

**Parameters:**
- `limit` (Integer, optional): default 50

**Returns:** `{ "success": true, "current_robot": "my-assistant", "count": 2, "robots": [{ "id": 5, "name": "my-assistant", "node_count": 150, "created_at": "...", "last_active": "..." }] }`

## Tag Analysis Tools

### popular_tags

The most used tags. **Parameters:** `limit` (default 20), `timeframe` (natural language or ISO8601 range). **Returns:** `timeframe`, `count`, `tags`.

### topic_relationships

Pairs of tags used on the same memories. **Parameters:** `min_shared_nodes` (default 2), `limit` (default 50). **Returns:** `count` and `relationships`, each `{ "topic1", "topic2", "shared_nodes" }`.

### search_by_tags

Memories carrying `tags`, ranked by relevance. **Parameters:** `tags` (required, exact names), `match` (`"any"` default, or `"all"`), `limit` (default 20), `timeframe`. **Returns:** `tags`, `match`, `count`, `results`.

### tag_tree

The tag hierarchy, or the branch under `prefix`, as `format` `"text"` (default), `"mermaid"` (with `direction` `TD` (default)/`LR`/`BT`/`RL`) or `"svg"`. **Returns:** `prefix`, `format` and the rendered `tree` string.

## Entity Tools

These twelve tools read and edit [named entities](entities.md). Every `entity` argument is a String: the entity's name, one of its aliases, or its id as digits (`"42"`). Case is ignored. It resolves to the canonical entity and covers everything merged into it.

Every tool that names an entity takes an optional `type` (String): the entity's type, for a name that entities of several types share. On `merge_entities` it applies to both entities; `unmerge_entity` has none. In the answers, `entity` is always `{ "id", "name", "type" }`.

Errors:

- An unknown entity: `{ "success": false, "error": "Entity not found: \"Nobody\"" }`.
- A name that entities of several types share: `"Mercury" names 2 entities (location #3, product #4); name one by its id, or pass type`.
- A type that is neither configured nor the type of a stored entity: `unknown entity type "bogus"; the known types are person, organization, location, product, event`.

The five reading tools are marked read-only; `forget_entity` and `delete_entity` are marked destructive.

### entities

List the entities memory mentions, most mentioned first. With `query`, search names and aliases instead (pg_trgm, typo-tolerant), most similar name first.

**Parameters:**
- `query` (String, optional): Name to search for; without it the tool lists
- `type` (String, optional): Only entities of this type
- `limit` (Integer, optional): default 20
- `min_similarity` (Float, optional): for `query` only, 0.0-1.0 (default: 0.3)
- `unmentioned` (Boolean, optional): List the entities no memory mentions, by name, instead (default: false). Not with `query`

**Returns:**
```json
{
  "success": true,
  "query": null,
  "type": "person",
  "unmentioned": false,
  "count": 1,
  "entities": [
    { "id": 7, "name": "Alice Chen", "type": "person", "description": null, "aliases": ["Dr. Chen"],
      "mention_count": 12, "first_seen_at": "2025-01-03T00:00:00Z", "last_seen_at": "2026-12-01T09:30:00Z" }
  ]
}
```

`aliases` holds every other name the entity answers to: its aliases and the names and aliases of entities merged into it. `mention_count` counts distinct active memories. Listing leaves out entities no active memory mentions; a search finds them too (`mention_count` 0, times null). A search hit on a merged entity returns the entity standing for it.

---

### entity

One entity's summary, as `{ "success": true, "entity": { ... } }` with the fields of an `entities` entry.

**Parameters:**
- `entity` (String, required)
- `type` (String, optional)

---

### related_entities

Entities mentioned in the same memories as an entity, strongest first. `weight` is the number of active memories mentioning both.

**Parameters:**
- `entity` (String, required)
- `type` (String, optional)
- `limit` (Integer, optional): default 10

**Returns:** `{ "success": true, "entity": { "id": 7, "name": "Alice Chen", "type": "person" }, "count": 1, "related": [{ "id": 9, "name": "Globex", "type": "organization", "weight": 4 }] }`

---

### entity_nodes

The memories that mention an entity, latest event first, with full content.

**Parameters:**
- `entity` (String, required)
- `type` (String, optional)
- `limit` (Integer, optional): default 20
- `timeframe` (String, optional): Only memories that happened then (as for `popular_tags`; `"auto"` is an error)
- `as_of` (String, optional): Only memories whose state was true at this time

**Returns:** `{ "success": true, "entity": { "id": 7, "name": "Alice Chen", "type": "person" }, "as_of": null, "timeframe": null, "count": 1, "nodes": [{ "id": 15, "content": "...", "tags": [...], "entities": [...], "occurred_at": "...", "created_at": "..." }] }`

---

### entity_report

Everything memory holds about an entity: the answer to "what do we hold about X".

**Parameters:**
- `entity` (String, required)
- `type` (String, optional)

**Returns:**
```json
{
  "success": true,
  "entity": { "id": 7, "name": "Alice Chen", "type": "person", "description": null, "aliases": ["Dr. Chen"],
              "mention_count": 1, "first_seen_at": "2024-03-01T00:00:00Z", "last_seen_at": "2024-03-01T00:00:00Z" },
  "counts": { "nodes": 1, "deleted_nodes": 1, "mentions": 1 },
  "related": [{ "id": 9, "name": "Globex", "type": "organization", "weight": 1 }],
  "nodes": [
    { "id": 15, "content": "Dr. Chen met Globex", "mentioned_as": ["Dr. Chen"],
      "occurred_at": "2024-03-01T00:00:00Z", "occurred_until": null, "valid_from": "2024-03-01T00:00:00Z",
      "valid_until": null, "created_at": "2026-12-05T17:17:36-06:00", "epistemic_status": "asserted", "confidence": null }
  ]
}
```

`nodes` holds the active memories, oldest event first. `deleted_nodes` counts soft-deleted memories that still mention the entity (stored until purged). `related` is the top 10.

---

### add_entity / remove_entity

`add_entity` records that a memory mentions an entity (`node_id`, `name`, `type`). The type must be a configured entity type. An unknown name becomes a new entity, and the node's propositions that name it get the mention too. Calling it again changes nothing. It returns `node_id`, `entity` (`id`, `name`, `type`) and the node's `entities`.

`remove_entity` removes every mention of an entity from one node (`node_id`, `entity`, optional `type`), and the mentions the node's propositions inherited. It returns `node_id`, `entity`, `removed` (0 when the node did not mention it) and the node's `entities`.

---

### merge_entities / unmerge_entity

`merge_entities` merges a duplicate into another entity (`entity`: the duplicate, `into`: the entity that stays, optional `type` for both). The duplicate's name, aliases and mentions count for the survivor from then on. Nothing is deleted or rewritten. Entities of different types are never merged: that is an error.

**Returns:** `{ "success": true, "merged": { "id": 12, "name": "A. Chen", "type": "person" }, "into": { "id": 7, "name": "Alice Chen", "type": "person" }, "message": "Merged into 'Alice Chen'. Use unmerge_entity to undo." }`

`unmerge_entity` undoes a merge (`entity`: the merged entity's own name, or its id) and returns that entity's summary. The entity gets back its aliases and mentions, including mentions written under its name while it was merged. It fails when no merged entity has that name, or when another entity took the name meanwhile.

---

### alias_entity

Record another name for an entity (`entity`, `alias_text`, optional `type`). Calling it again changes nothing. It returns the entity's summary. An alias that is another entity's name is refused: merge the two instead.

---

### forget_entity

Soft delete every active memory that mentions an entity. `restore` brings each one back with its mentions. The entity's row, name and aliases stay.

**Parameters:**
- `entity` (String, required)
- `type` (String, optional)
- `confirm` (String, required): Must be `"confirmed"`

**Returns:** `{ "success": true, "entity": { "id": 9, "name": "Globex", "type": "organization" }, "count": 2, "node_ids": [4539, 4538], "message": "Memories soft-deleted. Use restore on each node_id to recover." }`

---

### delete_entity

Delete an entity no memory mentions, such as one made by mistake. Afterwards no lookup finds its name. It is refused while active memories mention the entity (`forget_entity` or `remove_entity` first) or while other entities are merged into it (`unmerge_entity` first).

**Parameters:**
- `entity` (String, required)
- `type` (String, optional)

**Returns:** `{ "success": true, "entity": { "id": 7, "name": "Mercury", "type": "person" }, "message": "Entity deleted; no memory mentioned it." }`

## File Tools

Paths are resolved against the server's working directory; any readable markdown file can be loaded.

### load_file

Chunk a markdown file into memories and track it for re-sync. Unchanged files are skipped unless `force` is true.

**Parameters:** `path` (required), `force` (Boolean)

**Returns:** `{ "success": true, "file_path": "/abs/docs/guide.md", "file_source_id": 3, "chunks_created": 5, "chunks_updated": 0, "chunks_deleted": 0, "skipped": false }`

### load_directory

Load every file matching `pattern` (default `"**/*.md"`) under `path`. **Parameters:** `path` (required), `pattern`, `force`. **Returns:** `path`, `pattern`, `totals`, `errors` (files that failed) and per-file results in `files`.

### list_files

Loaded files (`id`, `file_path`, `file_size`, `chunk_count`, `sync_state`, `last_synced_at`), where `sync_state` is `"synced"`, `"needs_sync"` or `"missing"`.

### file_info

A loaded file's summary, `frontmatter` and `frontmatter_tags` (in `file`), and, unless `include_chunks` is false, its `chunks` (truncated content with `position`). **Parameters:** `path` (required), `include_chunks` (default true).

### unload_file

Soft-delete a file's chunks and forget the file source. **Parameters:** `path` (required). **Returns:** `file_path`, `chunks_deleted`.

### sync_files

Reload every loaded file that changed on disk. **Returns:** the counts `synced`, `skipped` (unchanged) and `missing`, and the lists in `files`.

## Maintenance Tools

### robot_teams_status

Cases waiting for each memory-maintenance robot team (`tag_curator`, `consolidator`, `contradiction_detector`, `archivist`, `entity_curator`). SQL only; no LLM calls. **Parameters:** `teams` (optional; default the configured teams). **Returns:** `teams` (cases per team) and `total`.

### run_robot_teams

Run one batch of each team. Teams act directly (merging tags, near-duplicate memories and duplicate entities, retiring contradicted memories, archiving cold ones); removals are soft deletes that `restore` undoes, and an entity merge is undone with `unmerge_entity`. Uses the configured LLM. See the [Robot Teams guide](robot-teams.md). **Parameters:** `teams` (optional). **Returns:** `teams`, `cases_handled` and the `pending` counts afterwards.

### enrich_pending

Do what background jobs missed: embeddings and tags for nodes without them, [entities](entities.md) for nodes not yet examined for them, and propositions for nodes not yet decomposed. **Parameters:** `kinds` (any of `"embeddings"`, `"tags"`, `"entities"`, `"propositions"`; default all, without `"entities"` while `entity.enabled` is off; naming `"entities"` extracts them anyway). **Returns:** `results` (per kind) and `pending` (`embeddings`, `tags`, `entities` still missing).

## Robot Group Tools

Robot Groups enable high-availability configurations with multiple robots sharing working memory. Groups support active/passive roles, failover, and real-time synchronization via PostgreSQL LISTEN/NOTIFY. Groups live in the MCP server process: they last for the session and are not shared with other clients. The session's robot (see [set_robot](#set_robot)) is the one that creates, joins and leaves groups.

### create_group

Create a new robot group; the session's robot joins it.

**Parameters:**
- `name` (String, required): Unique name for the group
- `max_tokens` (Integer, optional): Token budget for the shared working memory (default: 4000)
- `join_as` (String, optional): Role for the session's robot, `"active"` (default) or `"passive"`

**Returns:**
```json
{
  "success": true,
  "group_name": "research-team",
  "max_tokens": 4000,
  "robot_name": "researcher-1",
  "role": "active",
  "message": "Group 'research-team' created. Robot 'researcher-1' joined as active."
}
```

---

### list_groups

List the robot groups in this MCP session.

**Parameters:** None

**Returns:**
```json
{
  "success": true,
  "count": 1,
  "groups": [
    {
      "name": "research-team",
      "active_robots": ["researcher-1"],
      "passive_robots": ["researcher-2"],
      "total_members": 2,
      "in_sync": true,
      "token_utilization": 0.63
    }
  ]
}
```

`token_utilization` is a fraction of `max_tokens` (0.0 to 1.0).

---

### get_group_status

Get detailed status of a robot group.

**Parameters:**
- `name` (String, required): The group name

**Returns:**
```json
{
  "success": true,
  "group_name": "research-team",
  "status": {
    "name": "research-team",
    "active": ["researcher-1"],
    "passive": ["researcher-2"],
    "total_members": 2,
    "working_memory_nodes": 15,
    "working_memory_tokens": 2500,
    "max_tokens": 4000,
    "token_utilization": 0.63,
    "in_sync": true
  },
  "sync_stats": { "nodes_synced": 12, "evictions_synced": 0 }
}
```

---

### join_group

Add the session's robot to an existing group.

**Parameters:**
- `name` (String, required): The group to join
- `role` (String, optional): `"active"` (default) or `"passive"`

**Returns:**
```json
{
  "success": true,
  "group_name": "research-team",
  "robot_name": "researcher-2",
  "robot_id": 7,
  "role": "passive",
  "message": "Robot 'researcher-2' joined group 'research-team' as passive"
}
```

---

### leave_group

Remove the session's robot from a group.

**Parameters:**
- `name` (String, required): The group to leave

**Returns:**
```json
{
  "success": true,
  "group_name": "research-team",
  "robot_name": "researcher-2",
  "message": "Robot 'researcher-2' left group 'research-team'"
}
```

---

### group_remember

Store a memory and add it to the working memory of every group member. The session's robot is recorded as the originator.

**Parameters:**
- `group_name` (String, required): The target group
- `content` (String, required): The content to remember
- `tags` (Array<String>, optional): Tags for categorization
- `metadata` (Hash, optional): Key-value metadata

**Returns:**
```json
{
  "success": true,
  "node_id": 789,
  "group_name": "research-team",
  "originator": "researcher-1",
  "message": "Memory stored and synced to all group members"
}
```

---

### group_recall

Recall memories through the group's primary robot.

**Parameters:**
- `group_name` (String, required): The target group
- `query` (String, required): Search query
- `limit` (Integer, optional): Maximum results (default: 10)
- `strategy` (String, optional): `"vector"`, `"fulltext"`, or `"hybrid"` (default: `"hybrid"`)
- `timeframe`, `metadata`, `query_tags`, `with_relevance` (optional): As for [recall](#recall)

**Returns:** `group_name`, `query`, `strategy`, `count` and `results`, each result shaped as in [recall](#recall).

---

### get_group_working_memory

Get the nodes in the group's shared working memory, newest first.

**Parameters:**
- `group_name` (String, required): The target group

**Returns:**
```json
{
  "success": true,
  "group_name": "research-team",
  "count": 15,
  "token_count": 2500,
  "token_utilization": 0.63,
  "contents": [
    {
      "id": 789,
      "content": "Found relevant paper on embeddings",
      "tags": ["research:paper"],
      "occurred_at": "2024-01-15T10:30:00Z",
      "created_at": "2024-01-15T10:30:00Z"
    }
  ]
}
```

---

### promote_robot

Promote a passive robot to the active role.

**Parameters:**
- `group_name` (String, required): The target group
- `robot_name` (String, required): The passive robot to promote

**Returns:**
```json
{
  "success": true,
  "group_name": "research-team",
  "robot_name": "researcher-2",
  "message": "Robot 'researcher-2' promoted to active"
}
```

---

### failover

Promote the first passive robot to active. Fails when the group has no passive robot.

**Parameters:**
- `group_name` (String, required): The target group

**Returns:**
```json
{
  "success": true,
  "group_name": "research-team",
  "promoted_robot": "researcher-2",
  "message": "Failover complete. Robot 'researcher-2' is now active."
}
```

---

### sync_group

Force synchronization of every member's working memory.

**Parameters:**
- `group_name` (String, required): The target group

**Returns:**
```json
{
  "success": true,
  "group_name": "research-team",
  "synced_nodes": 4,
  "members_updated": 2,
  "in_sync": true,
  "message": "Synced 4 nodes to 2 members"
}
```

---

### clear_group_working_memory

Clear the group's shared working memory for every member. Memories stay in long-term memory.

**Parameters:**
- `group_name` (String, required)

**Returns:** `{ "success": true, "group_name": "research-team", "cleared": 30 }`

---

### transfer_working_memory

Hand one member's working memory to another (e.g., before a robot leaves the group).

**Parameters:**
- `group_name` (String, required)
- `from_robot` (String, required)
- `to_robot` (String, required)
- `clear_source` (Boolean, optional): Clear the source robot's working memory afterwards (default: true)

**Returns:** `{ "success": true, "group_name": "research-team", "from_robot": "researcher-1", "to_robot": "researcher-2", "clear_source": true, "transferred": 15 }`

---

### shutdown_group

Shut down a robot group and release its resources.

**Parameters:**
- `name` (String, required): The group to shut down

**Returns:**
```json
{
  "success": true,
  "group_name": "research-team",
  "message": "Group 'research-team' has been shutdown"
}
```

## Resources Reference

### htm://prompts/startup

A system prompt (plain text) that tells the robot it has HTM as its long-term memory: recall from memory before saying it does not know, remember what is worth keeping with hierarchical tags, treat memories as dated evidence, and which MCP tools to use for each. It names the session's robot once `set_robot` has been called, and the user from `$USER`.

Load it into the client's system prompt at the start of a session. Outside MCP, the same text comes from Ruby:

```ruby
HTM.startup_prompt(robot_name: htm.robot_name)            # Ruby API robots
HTM.startup_prompt(robot_name: "Assistant", channel: :mcp)  # adds the MCP tool guidance
```

### htm://statistics

Memory statistics as JSON.

```json
{
  "total_nodes": 500,
  "total_tags": 75,
  "total_entities": 40,
  "total_robots": 3,
  "current_robot": "my-assistant",
  "robot_id": 5,
  "robot_initialized": true,
  "embedding_provider": "lms",
  "embedding_model": "text-embedding-nomic-embed-text-v1.5"
}
```

`embedding_provider` and `embedding_model` are the configured values (e.g. `"gemini"`, `"text-embedding-004"`). `total_entities` counts the entities standing for themselves (merged ones are left out).

### htm://tags/hierarchy

Tag hierarchy as a text tree:

```
database
├── postgresql
│   ├── extensions
│   └── performance
└── mysql
ai
├── llm
│   ├── embeddings
│   └── prompts
└── rag
```

### htm://memories/recent

The 20 newest memories as `{ "recent_memories": [...] }`, each with `id`, truncated `content`, `tags`, `entities`, `occurred_at` and `created_at`.

### htm://entities

The 50 most mentioned [entities](entities.md) as `{ "count", "entities" }`, with the same entries as the [entities](#entities) tool.

### htm://groups

The robot groups in this MCP session, each with the status [get_group_status](#get_group_status) returns:

```json
{
  "count": 1,
  "groups": [
    {
      "name": "research-team",
      "active": ["researcher-1"],
      "passive": ["researcher-2"],
      "total_members": 2,
      "working_memory_nodes": 15,
      "working_memory_tokens": 2500,
      "max_tokens": 4000,
      "token_utilization": 0.63,
      "in_sync": true
    }
  ]
}
```

### htm://config

The active configuration, without credentials: `environment`, `embedding` (provider, model, dimensions), `tag` (provider, model), `proposition` (provider, model, enabled), `entity` (provider, model, enabled, types, resolution), `chunking` (chunk_size, chunk_overlap), `job_backend`, `week_start`, and `robots` (provider, model, teams, batch_size, idle_seconds).

### htm://files

Loaded files as `{ "count", "totals", "files" }`, each file with `file_path`, `chunk_count`, `sync_state` and `last_synced_at`.

## Client Configuration

### Claude Desktop

Add to `~/.config/claude/claude_desktop_config.json` (Linux/macOS) or `%APPDATA%\Claude\claude_desktop_config.json` (Windows):

```json
{
  "mcpServers": {
    "htm-memory": {
      "command": "htm",
      "args": ["mcp"],
      "env": {
        "HTM_DATABASE__URL": "postgresql://user@localhost:5432/htm_development"
      }
    }
  }
}
```

If `htm` is not in your PATH, use the absolute path:

```json
{
  "mcpServers": {
    "htm-memory": {
      "command": "/path/to/htm",
      "args": ["mcp"],
      "env": {
        "HTM_DATABASE__URL": "postgresql://user@localhost:5432/htm_development"
      }
    }
  }
}
```

After adding the configuration:
1. Restart Claude Desktop
2. Look for the HTM tools in the tools menu (hammer icon)
3. Start a conversation and ask Claude to remember something

### Claude Code

Register the server with the `claude` CLI:

```bash
claude mcp add htm-memory --env HTM_DATABASE__URL=postgresql://user@localhost:5432/htm_development -- htm mcp
```

Or add it to a project's `.mcp.json`:

```json
{
  "mcpServers": {
    "htm-memory": {
      "command": "htm",
      "args": ["mcp"],
      "env": {
        "HTM_DATABASE__URL": "postgresql://user@localhost:5432/htm_development"
      }
    }
  }
}
```

After adding the configuration:
1. Restart Claude Code or run `/mcp` to refresh
2. The HTM tools will appear with the `mcp__htm-memory__` prefix
3. Claude Code will automatically use HTM tools when appropriate

**Example prompts for Claude Code:**
```
Remember that this project uses PostgreSQL with pgvector for similarity search

Recall what architecture decisions we made for this project

What tags do we have related to database configuration?
```

### AIA (AI Assistant)

Add to `~/.config/aia/config.yml`:

```yaml
mcp_servers:
  htm-memory:
    command: htm
    args: ["mcp"]
    env:
      HTM_DATABASE__URL: postgresql://user@localhost:5432/htm_development
```

For project-specific configuration, add to `.aia/config.yml` in your project root:

```yaml
mcp_servers:
  htm-memory:
    command: htm
    args: ["mcp"]
    env:
      HTM_DATABASE__URL: postgresql://user@localhost:5432/htm_development
```

## Usage Examples

### Basic Workflow

1. **Set your robot identity** (do this first in each session):
   ```
   Set my robot name to "project-assistant"
   ```

2. **Store information as you work**:
   ```
   Remember that we decided to use Redis for caching with a 1-hour TTL
   ```

3. **Recall relevant context**:
   ```
   What caching decisions have we made?
   ```

4. **Browse by topic**:
   ```
   Show me all memories tagged with "architecture"
   ```

### Session Restoration

When starting a new session, you can restore context from a previous session:

1. **Set robot identity** (same name as before):
   ```
   Set robot name to "project-assistant"
   ```

   `set_robot` reloads that robot's working memory from the database (as many nodes as fit the token budget).

2. **Get working memory** (or `assemble_context` for one prompt-ready string):
   ```
   Get my working memory contents
   ```

3. **Review and continue**:
   The AI assistant will have access to your previous session's context.

### Project-Specific Memory

Use different robot names for different projects:

```
# For project A
Set robot name to "project-a-assistant"
Remember that project A uses React with TypeScript

# For project B
Set robot name to "project-b-assistant"
Remember that project B uses Vue with JavaScript
```

Each robot has its own working memory but shares the global long-term memory (hive mind). To keep a project's memories apart, point it at its own database with a different service name (`HTM_SERVICE__NAME=myproject` and a database named `myproject_development`).

### Using Robot Groups

Robot Groups enable high-availability configurations where multiple robots share working memory:

1. **Create a group** (the session's robot joins it as active):
   ```
   Create a robot group called "research-team" with a 4000 token budget
   ```

2. **Join another robot to the group** (switch the session's robot, then join):
   ```
   Set robot name to "researcher-2"
   Join group "research-team" as passive
   ```

3. **Store shared memories**:
   ```
   Remember in group "research-team" that we found a relevant paper on embeddings
   ```

4. **Recall from group context**:
   ```
   Recall from group "research-team" what we know about embeddings
   ```

5. **Handle failover**:
   ```
   Trigger failover for group "research-team"
   ```

6. **Check group status**:
   ```
   Show status of group "research-team"
   ```

### Searching with Typo Tolerance

Use fuzzy search when you're not sure of exact tag names:

```
Search for tags similar to "postgrsql"
```

This will find `database:postgresql` even with the typo.

## Session Management

### How Sessions Work

1. **Per-client isolation**: Each MCP client spawns its own server process
2. **Robot identity**: The `set_robot` tool establishes which robot you're using
3. **Working memory**: Each robot has its own working memory tracked in the database
4. **Hive mind**: All robots share the same long-term memory

### Best Practices

1. **Always set robot identity first**: Call `set_robot` at the start of each session
2. **Use consistent robot names**: Use the same name to maintain continuity
3. **Restore previous sessions**: `set_robot` reloads the robot's working memory; `get_working_memory` lists it and `assemble_context` turns it into a prompt
4. **Use descriptive robot names**: e.g., `"code-review-assistant"`, `"project-x-helper"`

## Troubleshooting

### Server Won't Start

**Error: `Database not configured.`**

Set `HTM_DATABASE__URL` or `HTM_DATABASE__NAME` (or `database.url` / `database.name` in a `--config` file or `~/.config/htm/htm.yml`):
```bash
export HTM_DATABASE__URL="postgresql://user@localhost:5432/htm_development"
```

**Error: `Cannot connect to database.`**

The server checks the connection before it starts; the message that follows says why it failed and what to try.

### Database Connection Issues

**Error: `could not connect to server`**
1. Verify PostgreSQL is running
2. Check your connection URL
3. Test with: `htm db verify`

**Error: `extension "vector" does not exist`**
```bash
# Install pgvector extension
psql htm_development -c "CREATE EXTENSION IF NOT EXISTS vector;"
psql htm_development -c "CREATE EXTENSION IF NOT EXISTS pg_trgm;"
```

### Client Can't Connect

**Claude Desktop doesn't show HTM tools:**
1. Verify the config file path is correct for your OS
2. Check that `htm` is in your PATH (or use an absolute path) and that `"args": ["mcp"]` is set
3. Restart Claude Desktop completely
4. Check Claude Desktop logs for errors

**Claude Code doesn't recognize tools:**
1. Run `/mcp` to refresh MCP connections
2. Verify config is valid JSON
3. Check that HTM_DATABASE__URL is set in the env section

### Embedding/Tag Errors

**Error: `Connection refused` (when using LM Studio)**
1. Start the server: `lms server start` (check with `curl http://localhost:1234/v1/models`)
2. Download required models:
   ```bash
   lms get nomic-embed-text-v1.5
   lms get google/gemma-3-4b
   ```

**Error: `API key invalid` (when using cloud providers)**
1. Verify the API key is set:
   ```bash
   echo $HTM_PROVIDERS__OPENAI__API_KEY  # or HTM_PROVIDERS__ANTHROPIC__API_KEY, HTM_PROVIDERS__GEMINI__API_KEY
   ```

### Debugging

Enable verbose logging by checking STDERR output:
```bash
htm mcp 2>&1 | tee mcp_debug.log
```

The server logs all tool calls and errors to STDERR.

## Environment Variables

Run `htm env` for a complete list. Key variables:

### Database

| Variable | Description |
|----------|-------------|
| `HTM_DATABASE__URL` | PostgreSQL connection URL (e.g., `postgresql://user:pass@localhost:5432/htm_development`) |

### Database (alternative to HTM_DATABASE__URL)

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_DATABASE__NAME` | Database name (`{service}_{environment}`, e.g. `htm_development`) | - |
| `HTM_DATABASE__HOST` | Database host | `localhost` |
| `HTM_DATABASE__PORT` | Database port | `5432` |
| `HTM_DATABASE__USER` | Database username | - |
| `HTM_DATABASE__PASSWORD` | Database password | - |
| `HTM_DATABASE__SSLMODE` | SSL mode | `prefer` |

### LLM Providers

HTM uses RubyLLM which supports multiple providers. Defaults to LM Studio (`lms`) for local development.

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_EMBEDDING__PROVIDER` | Embedding provider (`lms`, `openai`, `gemini`, etc.) | `lms` |
| `HTM_EMBEDDING__MODEL` | Embedding model (provider-specific) | `text-embedding-nomic-embed-text-v1.5` |
| `HTM_TAG__PROVIDER` | Tag extraction provider (also `claude_code`, `codex`, `copilot`, `apfel`) | `lms` |
| `HTM_TAG__MODEL` | Tag model | `google/gemma-3-4b` |
| `HTM_PROVIDERS__LMS__URL` | LM Studio server URL (if using LM Studio) | `http://localhost:1234/v1` |

### Cloud Provider API Keys

| Variable | Description |
|----------|-------------|
| `HTM_PROVIDERS__OPENAI__API_KEY` | OpenAI API key |
| `HTM_PROVIDERS__ANTHROPIC__API_KEY` | Anthropic API key |
| `HTM_PROVIDERS__GEMINI__API_KEY` | Google Gemini API key |
| `HTM_PROVIDERS__AZURE__API_KEY` | Azure OpenAI API key |
| `HTM_PROVIDERS__AZURE__ENDPOINT` | Azure OpenAI endpoint |

## Next Steps

- [Getting Started](getting-started.md) - HTM basics
- [Adding Memories](adding-memories.md) - Learn about tags and metadata
- [Recalling Memories](recalling-memories.md) - Search strategies
- [Multi-Robot Systems](../robots/multi-robot.md) - Working with multiple robots
- [Command Line (`htm`)](cli.md) - Every `htm` command
