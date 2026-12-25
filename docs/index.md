
<div align="center">
  <img src="assets/images/htm_demo.gif" alt="Tree of Knowledge" width="800">
</div>

<p>A hierarchical and temporal system for encoding, storing, and retrieving information—operating across varying levels of abstraction (from simple to detailed concepts and their relationships) and across time (from the present to the past).<br/>
</p>

## What does it mean?

- **Hierarchical**: operates across multiple levels of abstraction, from simple concepts to detailed relationships
- **Temporal**: functions across time, from the present moment to historical data
- **Memory function**: encodes, stores, and retrieves information

**HTM**: a hierarchical and temporal memory system that organizes and recalls information at multiple levels of detail over extended timeframes.

## Key Features

### Two-Tier Memory Architecture

HTM implements a realistic memory model inspired by human cognition:

- **Working Memory**: Token-limited active context optimized for immediate LLM consumption
- **Long-term Memory**: Durable PostgreSQL storage that persists forever

The two tiers work seamlessly together - working memory pulls from long-term storage as needed, and when space is limited it evicts the least frequently and least recently used memories (they stay in long-term storage).

### Never-Forget Philosophy

HTM follows a "never forget unless explicitly told" principle:

- All memories persist in long-term storage indefinitely
- Working memory evictions never delete data: it is already in long-term storage and stays there
- `forget()` is a soft delete by default; `restore()` brings a memory back
- Permanent deletion requires `soft: false, confirm: :confirmed`
- Superseded, merged and archived memories keep their history in `node_links` (see `timeline`)

### RAG-Based Retrieval

HTM uses advanced Retrieval-Augmented Generation techniques:

- **Vector Similarity Search**: Semantic search using pgvector with embeddings via RubyLLM (multiple providers supported)
- **Full-Text Search**: PostgreSQL full-text search for keyword matching
- **Hybrid Search**: Combines vector, full-text, tag and entity matches for best results
- **Temporal Filtering**: Natural language time queries like "last week" or "yesterday", matched against when a memory happened (or, with `time_axis: :recorded`, when it was stored)
- **Relevance Scoring**: Optional composite score from semantic similarity, tag overlap, recency and access frequency (`with_relevance: true`)

### Multi-Robot Hive Mind

HTM enables multiple AI robots to share a collective memory:

- All robots share access to global long-term memory, or to that of their [namespace](guides/namespaces.md)
- Track which robot said what and when
- Cross-robot context awareness and conversation continuity
- Query conversation timelines across multiple robots

### Pseudo Knowledge Graph

Build rich relationship networks between memories using a hierarchical taxonomy:

- Tag-based categorization with up to four levels of abstraction
- Weighted relationship edges between memories with similar embeddings or shared entities
- History links between a memory and the states it replaced
- Navigate memory relationship abstractions

## Quick Example

Here's how simple it is to get started with HTM:

```ruby
require 'htm'

# Configure HTM globally (optional - defaults to LM Studio for local development)
# HTM uses RubyLLM which supports multiple providers:
# :lms (default), :openai, :anthropic, :gemini, :azure, :bedrock, :deepseek, ...
HTM.configure do |config|
  config.embedding.provider = :lms                                  # or :openai, etc.
  config.embedding.model = 'text-embedding-nomic-embed-text-v1.5'   # provider-specific model
  config.tag.provider = :lms
  config.tag.model = 'google/gemma-3-4b'
end

# Initialize HTM for your robot
htm = HTM.new(
  robot_name: "Chat Assistant",
  working_memory_size: 128_000     # 128k tokens
)

# Remember information (embeddings generated automatically in background)
node_id = htm.remember(
  "We decided to use PostgreSQL for HTM storage",
  tags: ["database:postgresql", "architecture"],
  metadata: { category: "architecture", priority: "high" }
)

# Recall memories from the past
memories = htm.recall(
  "database decisions",            # Topic (first positional argument)
  timeframe: "last week",
  strategy: :hybrid
)

# Create context for your LLM from working memory
context = htm.working_memory.assemble_context(
  strategy: :balanced,
  max_tokens: 50_000
)

# Use context in your LLM prompt
response = llm.chat(
  system: "You are a helpful assistant. " \
          "Here's your memory context:\n#{context}",
  user: "What database did we decide to use?"
)

# Explicit deletion only when needed (soft delete by default)
htm.forget(node_id)                              # Soft delete (recoverable)
htm.forget(node_id, soft: false, confirm: :confirmed)  # Permanent delete
```

## Use Cases

HTM is perfect for:

- **AI Coding Assistants**: Remember project decisions, code patterns, and user preferences
- **Customer Service Bots**: Maintain conversation history and customer context
- **Personal AI Assistants**: Remember user preferences, habits, and important information
- **Research Assistants**: Build knowledge graphs from documents and conversations
- **Multi-Agent Systems**: Enable collaborative memory across multiple AI agents

## Architecture Overview

HTM consists of several key components working together:

![HTM Architecture Overview](assets/images/htm-architecture-overview.svg)

### Component Breakdown

- **HTM API**: Main interface for all memory operations
- **WorkingMemory**: Token-limited in-memory cache for immediate LLM use
- **LongTermMemory**: PostgreSQL-backed durable storage
- **EmbeddingService**: Generates vector embeddings via RubyLLM (supports LM Studio, Gemini, Azure, Bedrock, DeepSeek, and more)
- **TagService** / **PropositionService**: Extract hierarchical tags and atomic propositions via RubyLLM chat
- **Database** / **SequelConfig**: Schema management, migrations and the Sequel connection pool

## Organizing Memories

HTM has no fixed memory types. Each memory carries:

- **Tags**: hierarchical, colon-separated (`database:postgresql`), given by you or extracted by the LLM
- **Metadata**: any JSON you choose, e.g. `metadata: { category: "decision" }`, filterable in `recall`
- **Event time**: when it happened (`occurred_at`) and when its state was true (`valid_from`/`valid_until`)
- **Epistemic status**: `asserted`, `extracted`, `inferred` or `hypothesis`, with optional confidence and evidence
- **Entities**: the people, organizations, places, products and events it names, when [entity extraction](guides/entities.md) is enabled or you link them yourself

## Getting Started

Ready to add intelligent memory to your LLM application? Follow these steps:

1. **[Installation](getting-started/installation.md)**: Set up HTM, PostgreSQL, and your preferred LLM provider
2. **[Quick Start](getting-started/quick-start.md)**: Build your first HTM-powered application in 5 minutes
3. **[User Guide](guides/getting-started.md)**: Deep dive into all HTM features
4. **[API Reference](api/htm.md)**: Complete API documentation

## Community and Support

- **GitHub**: [https://github.com/madbomber/htm](https://github.com/madbomber/htm)
- **Issues**: Report bugs and request features
- **Discussions**: Ask questions and share your projects

## Philosophy

HTM is built on several core principles:

1. **Never Forget**: Data should persist unless explicitly deleted
2. **Context is King**: LLMs need rich, relevant context to perform well
3. **Time Matters**: Recent and temporal context is crucial for AI cognition
4. **Relationships Count**: Memories are interconnected, not isolated
5. **Hive Mind**: Multiple agents should share collective intelligence

## Credits

HTM is developed by [Dewayne VanHoozer](https://github.com/madbomber) with design assistance from Claude (Anthropic).

Licensed under the MIT License.

---

**Next Steps:**

- [Install HTM](getting-started/installation.md) and set up your environment
- Follow the [Quick Start Guide](getting-started/quick-start.md) to build your first application
- Explore the [User Guide](guides/getting-started.md) for advanced features
- Check out the [API Reference](api/htm.md) for detailed documentation
