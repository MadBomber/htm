# Getting Started with HTM

Welcome to HTM! This guide will help you build your first intelligent memory system for LLM-based applications.

## Prerequisites

Before starting, ensure you have:

1. **Ruby 4.0+** installed
2. **PostgreSQL 14+** (17 recommended) with pgvector and pg_trgm extensions
3. **LLM Provider** configured - LM Studio (`:lms`, default for local development), OpenAI, Anthropic, Gemini, or others via RubyLLM
4. Basic understanding of Ruby and LLMs

### Configuring an LLM Provider

HTM uses RubyLLM which supports multiple providers for generating embeddings and extracting tags.

**Option A: LM Studio (Recommended for Local Development)**

```bash
# Install LM Studio from https://lmstudio.ai (it ships the `lms` CLI)

# Download the default models
lms get nomic-embed-text-v1.5      # embeddings (text-embedding-nomic-embed-text-v1.5)
lms get google/gemma-3-4b          # tag and proposition extraction

# Start the local server and verify it is serving
lms server start
curl http://localhost:1234/v1/models
```

HTM's defaults already point at LM Studio (`http://localhost:1234/v1`); override the URL with `HTM_PROVIDERS__LMS__URL` if needed.

**Option B: Cloud Providers (e.g. OpenAI, Gemini)**

```bash
export HTM_PROVIDERS__OPENAI__API_KEY="sk-..."
export HTM_PROVIDERS__GEMINI__API_KEY="..."
```

Configure HTM:
```ruby
HTM.configure do |config|
  config.embedding.provider = :gemini
  config.embedding.model = 'text-embedding-004'   # 768 dimensions
  config.tag.provider = :openai
  config.tag.model = 'gpt-4o-mini'
end
```

**Option C: Other Providers** (Anthropic, Azure, Bedrock, DeepSeek, HuggingFace, OpenRouter)

Set the appropriate API key and configure HTM with your preferred provider.

Embeddings are stored as `sparsevec(2000)` with an HNSW index that allows at most 1,000 non-zero values, so embedding models with more than 1,000 dimensions (such as OpenAI's 1536-dimension `text-embedding-3-small`) are rejected. Pick a model of 1,000 dimensions or fewer.

For tag and proposition extraction you can also use the chat-only providers `:claude_code`, `:codex` or `:copilot` (driven by their CLIs) or `:apfel` (Apple on-device Foundation Models). They cannot generate embeddings.

!!! tip
    HTM uses vector embeddings to understand the semantic meaning of your memories, not just keyword matches. Any supported embedding model of 1,000 dimensions or fewer will work—choose based on your privacy, cost, and quality requirements.

## Installation

Add HTM to your Gemfile:

```ruby
gem 'htm'
```

Then install:

```bash
bundle install
```

Or install directly:

```bash
gem install htm
```

## Database Setup

HTM requires a PostgreSQL database with pgvector and pg_trgm. Set your database connection:

```bash
# Add to your .bashrc or .zshrc
export HTM_DATABASE__URL="postgresql://user:password@host:port/htm_development"
```

The database name must follow the `{service_name}_{environment}` convention (`htm_development`, `htm_test`, `htm_production`). See [Database Naming Convention](../database/naming-convention.md).

!!! warning
    Keep your database credentials secure. Never commit them to version control.

Initialize the database schema:

```ruby
require 'htm'

# Run once to create tables and indexes
HTM::Database.setup
```

Or from the command line:

```bash
htm db create   # create the database if it doesn't exist
htm db setup    # create tables and indexes, run migrations
htm db verify   # check the connection and pgvector
```

## Your First HTM Application

Let's build a simple application that demonstrates HTM's core features.

### Basic Initialization

```ruby
require 'htm'

# Create an HTM instance for your robot
htm = HTM.new(
  robot_name: "My Assistant",
  working_memory_size: 128_000  # 128K tokens
)

puts "Robot initialized: #{htm.robot_name}"
puts "Robot ID: #{htm.robot_id}"
```

!!! note
    Each HTM instance represents a "robot" - an agent with its own identity. All robots share the same long-term memory database (hive mind), but each has its own working memory.

### Adding Your First Memory

```ruby
# Add a fact about the user
node_id = htm.remember(
  "The user's name is Alice",             # Content
  tags: ["user", "identity"],             # Tags for categorization
  metadata: { category: "fact" }          # Metadata for priority/categorization
)

puts "Memory added with ID: #{node_id}"
```

### Using Tags and Metadata

HTM uses hierarchical tags and flexible metadata to categorize memories:

```ruby
# Facts: Immutable truths
htm.remember(
  "The user lives in San Francisco",
  tags: ["user:location"],
  metadata: { category: "fact", priority: "high" }
)

# Context: Conversation state
htm.remember(
  "Currently discussing database architecture for a new project",
  tags: ["conversation:topic"],
  metadata: { category: "context" }
)

# Preferences: User preferences
htm.remember(
  "User prefers Ruby over Python for scripting",
  tags: ["user:preference", "language:ruby"],
  metadata: { category: "preference" }
)

# Decisions: Design decisions
htm.remember(
  "Decided to use PostgreSQL instead of MongoDB for better consistency",
  tags: ["architecture", "database:postgresql"],
  metadata: { category: "decision", priority: "critical" }
)

# Code: Code snippets
htm.remember(
  "def greet(name)\n  puts \"Hello, \#{name}!\"\nend",
  tags: ["code:ruby", "pattern:function"],
  metadata: { category: "code", language: "ruby" }
)

# Questions: Unresolved questions
htm.remember(
  "Should we add Redis caching to improve performance?",
  tags: ["performance", "caching"],
  metadata: { category: "question", resolved: false }
)
```

!!! tip "Organizing Memories"
    - Use hierarchical tags (e.g., `user:preference`, `database:postgresql`)
    - Use metadata for structured data (priority, category, resolved status)
    - Combine tags and metadata for powerful filtering

### Retrieving Memories

Retrieve a specific memory by its ID:

```ruby
# Retrieve by ID (returned from remember())
memory = htm.long_term_memory.retrieve(node_id)

if memory
  puts "Found: #{memory["content"]}"     # a Hash with String keys
  puts "Created: #{memory["created_at"]}"
end
```

### Recalling from the Past

Use HTM's RAG capabilities to recall relevant memories:

```ruby
# Recall memories about databases from the last week
memories = htm.recall(
  "database architecture",  # Topic is first positional argument
  timeframe: "last week",   # when the memory happened (event time)
  strategy: :vector,        # default is :fulltext
  limit: 10,
  raw: true  # Get full hashes (vector search adds 'similarity')
)

memories.each do |memory|
  puts "- #{memory['content']}"
  puts "  Similarity: #{memory['similarity']}"
  puts
end
```

!!! note "How Recall Works"
    `recall` defaults to `:fulltext` (PostgreSQL full-text search with trigram fuzzy matching). `strategy: :vector` uses embeddings to find memories that are conceptually related, not just keyword matches, and `:hybrid` combines both. Recalled memories are also added to working memory. See [Search Strategies](search-strategies.md).

### Creating Context for LLMs

Assemble working memory into context for your LLM:

```ruby
# Get a balanced mix of frequently and recently used memories
context = htm.working_memory.assemble_context(
  strategy: :balanced,
  max_tokens: 50_000
)

# Use this context in your LLM prompt
prompt = <<~PROMPT
  Context from memory:
  #{context}

  User: What database did we decide to use?

  Assistant:
PROMPT

# Send to your LLM...
```

## Common Patterns

### Pattern 1: Session Memory

Store conversation turns as memories:

```ruby
class ConversationTracker
  def initialize(session_id)
    @htm = HTM.new(robot_name: "Chat-#{session_id}")
    @turn = 0
  end

  def add_turn(user_message, assistant_response)
    @turn += 1

    # Store user message
    @htm.remember(
      user_message,
      tags: ["conversation", "user", "turn:#{@turn}"],
      metadata: { category: "context", turn: @turn, role: "user" }
    )

    # Store assistant response
    @htm.remember(
      assistant_response,
      tags: ["conversation", "assistant", "turn:#{@turn}"],
      metadata: { category: "context", turn: @turn, role: "assistant" }
    )
  end

  def recall_context
    @htm.working_memory.assemble_context(strategy: :recent, max_tokens: 10_000)
  end
end
```

### Pattern 2: Knowledge Base

Build a queryable knowledge base:

```ruby
class KnowledgeBase
  def initialize
    @htm = HTM.new(robot_name: "Knowledge Bot")
  end

  def add_fact(fact, category:, tags: [])
    @htm.remember(
      fact,
      tags: tags,
      metadata: { category: category, priority: "high" }
    )
  end

  def query(question)
    # Search all memories (no timeframe) for relevant facts
    @htm.recall(
      question,
      strategy: :hybrid,
      limit: 5
    )
  end
end

# Usage
kb = KnowledgeBase.new
kb.add_fact(
  "Ruby 3.0 introduced Ractors for parallel execution",
  category: "programming",
  tags: ["ruby", "concurrency"]
)

results = kb.query("How does Ruby handle parallelism?")
```

### Pattern 3: Decision Journal

Track architectural decisions over time:

```ruby
class DecisionJournal
  def initialize(project_name)
    @htm = HTM.new(robot_name: "Architect-#{project_name}")
  end

  def record_decision(title, rationale, alternatives: [], tags: [])
    decision = <<~DECISION
      Decision: #{title}

      Rationale: #{rationale}

      #{alternatives.any? ? "Alternatives considered: #{alternatives.join(', ')}" : ''}
    DECISION

    @htm.remember(
      decision,
      tags: tags + ["decision"],
      metadata: { category: "decision", priority: "critical" }
    )
  end

  def get_decision_history(topic)
    @htm.recall(
      topic,
      timeframe: "last year",
      limit: 20,
      raw: true
    ).sort_by { |d| d['created_at'] }
  end
end
```

## Monitoring Memory Usage

Check working memory utilization:

```ruby
# Get current statistics
wm = htm.working_memory
puts "Nodes in working memory: #{wm.node_count}"
puts "Tokens used: #{wm.token_count} / #{wm.max_tokens}"
puts "Utilization: #{wm.utilization_percentage}%"

# Get comprehensive stats using the Sequel models
puts "Total nodes in long-term: #{HTM::Models::Node.count}"
puts "Active robots: #{HTM::Models::Robot.count}"
```

!!! tip
    Monitor working memory utilization regularly. If you consistently hit 100%, consider increasing `working_memory_size` or recalling fewer memories at a time. Eviction never deletes anything: evicted memories stay in long-term memory.

## Best Practices for Beginners

### 1. Use Descriptive Content

```ruby
# Good: Clear, self-contained content
htm.remember(
  "User prefers dark theme for all interfaces",
  tags: ["user:preference", "ui:theme"],
  metadata: { category: "preference" }
)

# Bad: Vague or context-dependent
htm.remember("prefers dark", tags: ["pref"])
```

### 2. Use Metadata for Priority

```ruby
# Critical facts
htm.remember(
  "Production API endpoint: https://api.example.com",
  tags: ["api", "production"],
  metadata: { priority: "critical", category: "fact" }
)

# Important decisions
htm.remember(
  "Using microservices architecture for scalability",
  tags: ["architecture", "decision"],
  metadata: { priority: "high", category: "decision" }
)

# Contextual information
htm.remember(
  "Currently discussing weather API integration",
  tags: ["context", "conversation"],
  metadata: { priority: "medium", category: "context" }
)

# Temporary notes
htm.remember(
  "Remember to check server logs after deployment",
  tags: ["todo", "temporary"],
  metadata: { priority: "low", category: "note" }
)
```

### 3. Use Tags Liberally

```ruby
htm.remember(
  "Chose PostgreSQL for data persistence due to ACID compliance",
  tags: [
    "database",
    "architecture",
    "backend",
    "persistence",
    "database:postgresql"
  ],
  metadata: { category: "decision", priority: "high" }
)
```

### 4. Use Hierarchical Tags for Relationships

```ruby
# Add related memories using hierarchical tags
htm.remember(
  "Use PostgreSQL for primary data storage",
  tags: ["decision:database", "database:postgresql"],
  metadata: { category: "decision" }
)

htm.remember(
  "PG.connect(host: 'localhost', dbname: 'app_production')",
  tags: ["code:ruby", "database:postgresql", "decision:database"],
  metadata: { category: "code", language: "ruby" }
)

# Find memories under both tags
htm.long_term_memory.search_by_tags(tags: ["database:postgresql", "decision:database"], match: :all, limit: 10)
```

### 5. Clean Up When Needed

```ruby
# Store the node_id when creating memories you may want to remove
node_id = htm.remember("Temporary calculation result", tags: ["scratch"])

# Later, soft delete (recoverable)
htm.forget(node_id)

# Or permanently delete with confirmation
htm.forget(node_id, soft: false, confirm: :confirmed)
```

!!! warning
    Permanent deletion requires explicit confirmation to prevent accidental data loss. Use soft delete (default) when possible - you can always restore with `htm.restore(node_id)`.

## Troubleshooting

### LLM Provider Connection Issues

**If using LM Studio:**

```bash
# Check the LM Studio server is running
curl http://localhost:1234/v1/models

# If not running, start it
lms server start

# Verify the models are downloaded
lms ls
```

**If using cloud providers:**

```bash
# Verify API key is set
echo $HTM_PROVIDERS__OPENAI__API_KEY      # or HTM_PROVIDERS__ANTHROPIC__API_KEY, HTM_PROVIDERS__GEMINI__API_KEY, etc.

# Test connectivity
curl https://api.openai.com/v1/models -H "Authorization: Bearer $HTM_PROVIDERS__OPENAI__API_KEY"
```

### Database Connection Issues

```bash
# Test your connection and pgvector
htm db verify

# Show database size, tables and extensions
htm db info
```

### Memory Not Found

```ruby
# Retrieve by node_id (returned from remember())
node_id = 123  # Use the ID you saved when creating the memory
memory = htm.long_term_memory.retrieve(node_id)

if memory.nil?
  puts "Memory not found. Check the node ID."
else
  puts "Found: #{memory["content"]}"
end

# Or search for memories by content
results = htm.recall("what I'm looking for", timeframe: "last month", limit: 5)
if results.empty?
  puts "No matching memories found."
else
  puts "Found #{results.length} matches"
end
```

## Next Steps

Now that you understand the basics, explore these guides:

- [**Adding Memories**](adding-memories.md) - Deep dive into memory types and metadata
- [**Recalling Memories**](recalling-memories.md) - Master search strategies and retrieval
- [**Context Assembly**](context-assembly.md) - Optimize context for your LLM
- [**Working Memory**](working-memory.md) - Understand token limits and eviction

## Complete Example

Here's a complete working example combining everything:

```ruby
require 'htm'

# Initialize
htm = HTM.new(
  robot_name: "Demo Bot",
  working_memory_size: 128_000
)

# Add various memories
htm.remember(
  "User's name is Alice and she's a software engineer",
  tags: ["user", "identity", "profession"],
  metadata: { category: "fact", priority: "high" }
)

htm.remember(
  "Decided to use HTM for managing conversation memory",
  tags: ["architecture", "memory", "decision"],
  metadata: { category: "decision", priority: "critical" }
)

htm.remember(
  "Alice prefers detailed explanations with examples",
  tags: ["user", "communication", "user:preference"],
  metadata: { category: "preference" }
)

# Recall relevant memories
memories = htm.recall(
  "user preferences",  # Topic is positional
  timeframe: "last week",
  limit: 5,
  raw: true  # Get full node hashes
)

puts "Found #{memories.length} relevant memories:"
memories.each do |m|
  puts "- #{m['content']}"
end

# Create context for LLM
context = htm.working_memory.assemble_context(strategy: :balanced)
puts "\nContext length: #{context.length} characters"

# Check stats
wm = htm.working_memory
puts "\nMemory statistics:"
puts "- Total nodes in database: #{HTM::Models::Node.count}"
puts "- Working memory nodes: #{wm.node_count}"
puts "- Working memory: #{wm.utilization_percentage}% full"
```

Happy coding with HTM!
