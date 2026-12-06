# Propositions: Atomic Fact Extraction

Proposition extraction breaks complex text into atomic, self-contained factual statements. This improves RAG retrieval accuracy by storing granular facts that can be matched more precisely.

## Overview

Proposition extraction is enabled by default (`proposition.enabled: true`). When it is on, HTM:

1. Stores the original content as a node
2. Enqueues a `GeneratePropositionsJob` that extracts atomic propositions from the content
3. Creates an independent node for each proposition
4. Gives each proposition its own embedding and tags

## What is a Proposition?

A proposition is an atomic factual statement that:

- Expresses a **single fact** or claim
- Is **understandable without context**
- Uses **full names**, not pronouns
- Includes relevant **dates, times, and qualifiers**
- Contains **one subject-predicate relationship**

### Example

**Original text:**
> "In 1969, Neil Armstrong became the first person to walk on the Moon during Apollo 11."

**Extracted propositions:**
- "Neil Armstrong was an astronaut."
- "Neil Armstrong walked on the Moon in 1969."
- "Neil Armstrong was the first person to walk on the Moon."
- "Neil Armstrong walked on the Moon during the Apollo 11 mission."
- "The Apollo 11 mission occurred in 1969."

## Configuration

### Enable or Disable Proposition Extraction

Extraction is on unless you turn it off:

```ruby
# Via configuration block
HTM.configure do |config|
  config.proposition.enabled = true   # false turns extraction off
  config.proposition.provider = :lms  # or :openai, :anthropic, :claude_code, etc.
  config.proposition.model = 'google/gemma-3-4b'
end

# Or via environment variable
# HTM_PROPOSITION__ENABLED=false
```

`proposition.min_length` (10 characters), `proposition.max_length` (1000 characters) and `proposition.min_words` (5 words) bound what counts as a proposition; lines from the LLM outside these limits are dropped.

### Provider Options

Proposition extraction uses LLM chat completion. Configure your preferred provider:

| Provider | Model Examples |
|----------|----------------|
| `:lms` (LM Studio, default) | `google/gemma-3-4b`, or any chat model downloaded in LM Studio |
| `:openai` | `gpt-4o-mini`, `gpt-4o` |
| `:anthropic` | `claude-3-haiku-20240307` |
| `:gemini` | `gemini-1.5-flash` |
| `:claude_code`, `:codex`, `:copilot` | Chat via the respective CLI (no embeddings) |
| `:apfel` | Apple on-device Foundation Models |

```ruby
HTM.configure do |config|
  config.proposition.enabled = true

  # Use OpenAI for higher quality extraction
  config.proposition.provider = :openai
  config.proposition.model = 'gpt-4o-mini'
end
```

## How It Works

### Workflow

```mermaid
sequenceDiagram
    participant User
    participant HTM
    participant Job as GeneratePropositionsJob
    participant PropositionService
    participant LLM
    participant Database

    User->>HTM: remember("Complex text...")
    HTM->>Database: Save original node
    HTM->>Job: Enqueue (background)
    HTM-->>User: node_id
    Job->>PropositionService: extract(content)
    PropositionService->>LLM: Parse into atomic facts
    LLM-->>PropositionService: ["Prop 1", "Prop 2", ...]
    loop For each proposition
        Job->>Database: Create proposition node + derived_from link
    end
```

### Proposition Nodes

Proposition nodes have the [epistemic status](epistemic-status.md) `extracted`: they restate their source rather than adding anything to it. (A file chunk is also `extracted`; a proposition is an extracted node with no `source_id`.) Each one also gets a `derived_from` row in `node_links`, with `process: 'proposition_job'`, that points at the node it was extracted from. Permanently deleting the source removes the link, and `htm db purge_all` then deletes the orphaned propositions it leaves behind. A proposition whose text is already stored is not created twice.

A proposition takes its source's [event time](event-time.md) (`time_source: 'derived'`), unless it states its own ("... in March 2025"), which is read relative to when the source was recorded.

A proposition also inherits its source's [named entities](entities.md#propositions): each entity the source mentions is linked to the proposition when the proposition's text names it (by canonical name, alias or the spelling the source used). No LLM is called for this, and it happens whether or not entity extraction is enabled, so entities linked by hand are inherited too.

## Usage

### Basic Usage

```ruby
htm = HTM.new(robot_name: "Proposition Demo")

# With extraction enabled (the default), this creates multiple nodes
node_id = htm.remember(
  "PostgreSQL 16 was released in September 2023 with improved query performance and new JSON features."
)

# The original node is stored at once; the job then adds propositions such as:
# - "PostgreSQL 16 was released in September 2023."
# - "PostgreSQL 16 includes improved query performance."
# - "PostgreSQL 16 includes new JSON features."
```

### Direct Extraction

You can extract propositions without storing them (`HTM.extract_propositions` calls `HTM::PropositionService.extract` directly, whether or not `proposition.enabled` is set):

```ruby
propositions = HTM.extract_propositions(
  "Ruby 3.3 introduced YJIT improvements and the Prism parser."
)
# => [
#   "Ruby 3.3 introduced YJIT improvements.",
#   "Ruby 3.3 introduced the Prism parser.",
#   "YJIT is a just-in-time compiler for Ruby.",
#   "Prism is a parser for Ruby."
# ]

# Manually store if needed
propositions.each { |p| htm.remember(p) }
```

### Querying Propositions

```ruby
# Find all proposition nodes
propositions = HTM::Models::Node.propositions

# Find propositions from a specific source (derived_from links)
related = HTM::Models::Node.from_sources([123])

# Include propositions in recall (default behavior)
results = htm.recall("PostgreSQL features", strategy: :hybrid)
```

## Recursion Prevention

Proposition nodes do **not** trigger further proposition extraction. This prevents infinite recursion: the job stores propositions directly, without `remember`, and skips any node it made itself (one with a `derived_from` link whose `process` is `proposition_job`). Every node `remember` newly stores gets the job, file chunks included, so a loaded file yields propositions; a `remember` that matched an existing node does not:

```ruby
# Original node → triggers proposition extraction
htm.remember("Complex statement about many things.")

# Proposition nodes → do NOT trigger extraction
# (they are stored by the job, never through remember)
```

## Performance Considerations

### Processing Time

Proposition extraction adds latency:

| Provider | Typical Latency |
|----------|-----------------|
| LM Studio (local) | 1-3 seconds |
| OpenAI | 0.5-1 second |
| Anthropic | 0.5-1 second |

### Async Processing

With an async job backend (the default is `:fiber`), extraction happens in the background:

```ruby
HTM.configure do |config|
  config.proposition.enabled = true
  config.job.backend = :fiber  # or :active_job, :sidekiq, :thread; :inline runs it synchronously
end

# Returns immediately, propositions created async
node_id = htm.remember("Complex content...")
```

### Storage Impact

Proposition extraction increases storage:

- Original node: 1 record
- Propositions: 3-10 additional records (typical)
- Each proposition gets its own embedding

## Best Practices

### When to Use Propositions

**Good use cases:**
- Dense factual content (Wikipedia, documentation)
- Complex statements with multiple facts
- Content that will be queried for specific facts

**Less suitable:**
- Simple, atomic statements
- Conversational content
- Content where context is critical

### Quality Tuning

Use a capable model for better extraction:

```ruby
# Higher quality (slower, costs more)
config.proposition.provider = :openai
config.proposition.model = 'gpt-4o'

# Balanced (faster, local)
config.proposition.provider = :lms
config.proposition.model = 'google/gemma-3-4b'
```

### Selective Extraction

Enable/disable per operation if needed:

```ruby
# Temporarily disable for specific content
original_setting = HTM.config.proposition.enabled
HTM.config.proposition.enabled = false
htm.remember("Simple fact that doesn't need decomposition.")
HTM.config.proposition.enabled = original_setting
```

## Command Line

```bash
# Rebuild all propositions (deletes every proposition node and extracts them again)
htm db rebuild_propositions

# Extract propositions from nodes that have none yet
htm enrich process_propositions

# Break text into propositions without storing them (--remember stores each one)
htm propositions "Ruby 3.3 introduced YJIT improvements and the Prism parser."
```

## Related Documentation

- [Adding Memories](adding-memories.md) - Core memory operations
- [Search Strategies](search-strategies.md) - Querying memories
- [Tags](tags.md) - Hierarchical tagging (propositions get tags too)
- [Named Entities](entities.md) - Who and what a memory is about (propositions inherit them)
- [API Reference: PropositionService](../api/yard/HTM/PropositionService.md)
