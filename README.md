
<div align="center">
  <div style="background: linear-gradient(135deg, #90EE90 0%, #32CD32 100%); border: 4px solid #228B22; border-radius: 12px; padding: 20px; margin: 20px auto; max-width: 800px; box-shadow: 0 8px 16px rgba(34, 139, 34, 0.3);">
    <p style="color: #000; font-size: 27px; font-weight: bold; margin: 0; line-height: 1.6;">
        <strong>Version 0.4.0: narrow a search, keep customers apart, and name things as your field does.</strong>
    </p>
    <p style="color: #000; font-size: 18px; margin: 12px 0 0; line-height: 1.6; text-align: left;">
        <strong>Recall that can narrow.</strong> Filter by tags and by one of several metadata values,
        <code>count</code> what matches, see how the matches spread with <code>facets</code>, page with
        <code>offset:</code>, and count documents stored as several memories with <code>distinct:</code>.<br/>
        <strong>Namespaces and sessions.</strong> One database keeps the memories of different customers
        apart, and a session groups the memories of one conversation.<br/>
        <strong>Domain profiles.</strong> The entity types of a field, tags from a published vocabulary
        such as MeSH, and entity authorities such as HGNC; a namespace can have a domain of its own.<br/>
        <strong>Steps that failed for good leave a record</strong> that can be listed and run again.<br/>
        <strong>Extensions.</strong> A gem or an application can keep its own prefixed tables and
        migrations in HTM's database.<br/>
        <strong>Better recall.</strong> Reranked hybrid results, <code>recall(now:)</code>, embedding task
        prefixes, and vector searches that return more of the nearest memories.<br/>
        Eight migrations are needed, and the commands and MCP tools are in
        <a href="https://github.com/MadBomber/htm-cli">htm-cli</a> 0.4.0. See the
        <a href="CHANGELOG.md">CHANGELOG</a> for everything that changed and how to upgrade from 0.3.0.
    </p>
    <p style="color: #000; font-size: 18px; margin: 12px 0 0; line-height: 1.6;">
        <strong>Fiber-based job backend</strong> (<code>:fiber</code>) is the default.
        Embedding, tagging, and proposition extraction run as background jobs.
    </p>
  </div>


  <h1>HTM</h1>
  <img src="docs/assets/images/htm_demo.gif" alt="Tree of Knowledge is Growing" width="400">

  <p><strong>Give your AI tools a shared, persistent memory.</strong></p>

  <p>
    <a href="https://rubygems.org/gems/htm"><img src="https://img.shields.io/gem/v/htm.svg" alt="Gem Version"></a>
    <a href="https://github.com/madbomber/htm/blob/main/LICENSE"><img src="https://img.shields.io/badge/license-MIT-blue.svg" alt="License"></a>
  </p>
</div>

<br/>

## The Problem

Your AI assistants are brilliant but forgetful. Claude Desktop doesn't remember what Claude Code learned. Your custom chatbot can't recall what happened yesterday. Every tool starts fresh, every session.

**HTM fixes this.**

Connect all your MCP-enabled tools to the same long-term memory. What one robot learns, all robots remember. Context persists across sessions, tools, and time.

## What is HTM?

- **Hierarchical**: Organizes information from simple concepts to detailed relationships
- **Temporal**: Retrieves memories across time—from moments ago to months past
- **Memory**: Encodes, stores, and recalls information with semantic understanding

HTM is a Ruby gem that provides durable, shared memory for LLM-powered applications.

## Key Capabilities

### MCP Server — Connect Any AI Tool

The [htm-cli](https://github.com/MadBomber/htm-cli) gem adds a Model Context Protocol server with 81 tools covering memory, tags, entities, files, robot teams and robot groups. Connect Claude Desktop, Claude Code, AIA, or any MCP-compatible client:

```bash
gem install htm-cli   # installs this gem too
```

```json
{
  "mcpServers": {
    "htm": {
      "command": "htm",
      "args": ["mcp"],
      "env": { "HTM_DATABASE__URL": "postgresql://localhost/htm_development" }
    }
  }
}
```

The `htm` executable, also from htm-cli, starts the server and manages HTM from the command line:

```bash
htm mcp          # Start the MCP server
htm db setup     # Initialize database schema
htm db verify    # Check the connection and pgvector
htm db stats     # Show record counts for the HTM tables
htm recall "how do we store embeddings"   # Search memory
htm remember "We chose pgvector" -t database:postgresql
htm env          # List the configuration environment variables
htm help         # Every command (recall, remember, forget, wm, db, tags, ...)
```

See the [Command Line reference](https://madbomber.github.io/htm-cli/) for every command. This gem is the library on its own: it installs no executable.

Now your AI assistant can remember and recall across sessions:
- Store decisions, preferences, and context
- Search memories with natural language
- Build knowledge that compounds over time

### Hive Mind — Shared Knowledge Across Robots

All robots share the same global memory. What one learns, all can access:

```ruby
# Claude Desktop remembers a user preference
claude_desktop.remember("User prefers dark mode and concise responses")

# Later, Claude Code can recall it
claude_code.recall("user preferences")
# => ["User prefers dark mode and concise responses"]
```

Every tool builds on what came before. No more repeating yourself.

### Long-Term Memory — Never Forget

Two-tier architecture ensures nothing is lost:

- **Working Memory**: Token-limited context for immediate use
- **Long-Term Memory**: Durable PostgreSQL storage with vector search

Memories persist forever unless explicitly deleted. Working memory evicts to long-term storage—it never deletes.

```ruby
htm.remember("PostgreSQL with pgvector handles our vector search")

# Months later...
htm.recall("database decisions", timeframe: "last year")
# => Still there
```

### Robot Groups — High Availability

Coordinate multiple robots with shared working memory and instant failover:

```ruby
group = HTM::RobotGroup.new(
  name: 'support-ha',
  active: ['primary'],
  passive: ['standby']
)

# Primary fails? Standby takes over instantly
group.failover!
```

Real-time synchronization via PostgreSQL LISTEN/NOTIFY. Add or remove robots dynamically.

## Quick Start

```bash
gem install htm       # the library
gem install htm-cli   # the htm command and the MCP server, if you want them
```

```ruby
require 'htm'

# Initialize
htm = HTM.new(robot_name: "MyAssistant")

# Remember
htm.remember("User's project uses Rails 7 with PostgreSQL")

# Recall
memories = htm.recall("tech stack", timeframe: "last month")
```

For MCP integration, database setup, and configuration options, see the [full documentation](https://madbomber.github.io/htm).

## Features at a Glance

| Feature | Description |
|---------|-------------|
| **MCP Server** | 81 tools for AI assistant integration (the htm-cli gem) |
| **Hive Mind** | Shared memory across all robots |
| **Vector Search** | Semantic retrieval with pgvector |
| **Hybrid Search** | Combines vector + full-text matching |
| **Graph Traversal** | CTE-based relationship traversal via edges weighted by embedding similarity and shared entities |
| **Temporal Queries** | "last week", "yesterday", date ranges, filtered by when events happened (or were recorded), plus `as_of` validity |
| **Memory Timelines** | `remember(supersedes:)` retires outdated facts; `timeline` and `recall(include_history:)` show how a memory changed |
| **Epistemic Status** | Each memory is asserted, extracted, inferred or a hypothesis, with evidence and confidence; `confirm` and `first_mention` |
| **Explainable Recall** | `recall(explain: true)` shows each result's rank and score in every search that found it; an optional recall log records which query returned which memories |
| **Named Entities** | Optional LLM extraction of the people, organizations, places, products and events a memory names, resolved to one record each; recall, timelines and reports by entity |
| **Write Gate** | Optional deterministic check that keeps terminal output, stack traces and secrets out of memory (`write_gate.mode`), with an audit for what is already stored |
| **Auto-Tagging** | LLM extracts hierarchical tags automatically |
| **Auto-Relationships** | Weighted edges between nodes with similar embeddings or shared entities, computed in the background |
| **Robot Groups** | High-availability with failover |
| **Rails Integration** | Auto-configures via Railtie, uses ActiveJob |
| **Telemetry** | Optional OpenTelemetry metrics |

## Requirements

- Ruby 4.0+
- PostgreSQL with pgvector and pg_trgm extensions
- [LM Studio](https://lmstudio.ai) (default, `:lms` provider) or any supported local or cloud provider for embeddings and classifications

## Documentation

**[https://madbomber.github.io/htm](https://madbomber.github.io/htm)**

- [Installation & Setup](https://madbomber.github.io/htm/getting-started/)
- [MCP Server Guide](https://madbomber.github.io/htm-cli/mcp/server/)
- [Rails Integration](https://madbomber.github.io/htm/examples/rails-integration/)
- [API Reference](https://madbomber.github.io/htm/api/)

## Why "Robots" Instead of "Agents"?

> "What's in a name? That which we call a rose
> By any other name would smell as sweet."
> — Shakespeare, *Romeo and Juliet*

Shakespeare argues names are arbitrary. In software, we respectfully disagree—names shape expectations and understanding.

HTM uses "robots" rather than the fashionable "agents" for several reasons:

- **Semantic clarity**: "Agent" is overloaded—user agents, software agents, real estate agents, secret agents. "Robot" is specific to automated workers.

- **Honest about capabilities**: "Agent" implies autonomy and genuine decision-making. These systems follow instructions—they don't have agency. "Robot" acknowledges what they actually are: tools.

- **Avoiding the hype cycle**: "AI Agent" and "Agentic AI" became buzzwords in 2023-2024, often meaning nothing more than "LLM with a prompt." We prefer terminology that will age well.

- **Many "agent" frameworks are prompt wrappers**: Look under the hood of popular agent libraries and you'll often find a single prompt in a for-loop. Calling that an "agent" sets false expectations.

- **Rich heritage**: "Robot" comes from Karel Čapek's 1920 play *R.U.R.* (from Czech *robota*, meaning labor). Isaac Asimov gave us the Three Laws. There's decades of thoughtful writing about robot ethics and behavior. "Agent" has no comparable tradition.

- **Personality**: Robots are endearing—R2-D2, Wall-E, Bender. They have cultural weight that "agent" lacks.

Honest terminology leads to clearer thinking. These are robots: tireless workers with perfect memory, executing instructions on our behalf. That's exactly what HTM helps them do better.

## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/madbomber/htm.

## License

The gem is available as open source under the terms of the [MIT License](https://opensource.org/licenses/MIT).
