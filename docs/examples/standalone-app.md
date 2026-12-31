# Standalone Application Example

A simple Ruby application demonstrating HTM's core features with full RubyLLM integration.

**Source:** [`examples/06_example_app/app.rb`](https://github.com/madbomber/htm/blob/main/examples/06_example_app/app.rb)

## Overview

The standalone example demonstrates:

- HTM initialization and configuration
- RubyLLM integration for embeddings and tags
- Remembering information with automatic processing
- Inspecting the generated tags and embeddings
- Comparing search strategies (fulltext, vector, hybrid)

## Prerequisites

```bash
# The htm_examples database (examples_helper.rb points HTM at it)
asgard examples setup

# LM Studio for embeddings and tags (install from https://lmstudio.ai)
lms server start
lms get nomic-embed-text-v1.5
lms get google/gemma-3-4b
```

## Running

```bash
ruby examples/06_example_app/app.rb
```

## Code Walkthrough

### Configuration

```ruby
require_relative '../examples_helper'
require 'ruby_llm'
require 'logger'

HTM.configure do |c|
  # Logger
  c.logger = Logger.new($stdout)
  c.logger.level = Logger::INFO

  # Providers and models come from the configuration files and HTM_* variables
  c.providers.lms.url = ENV['HTM_PROVIDERS__LMS__URL'] || 'http://localhost:1234/v1'

  # Apply default implementations
  c.reset_to_defaults
end
```

The app then checks that the LM Studio server answers (`GET <lms url>/models`); if it does not, it warns that embeddings and tags will not be generated and carries on.

### Creating an HTM Instance

```ruby
htm = HTM.new(robot_name: "Example App Robot")
```

### Remembering Information

```ruby
# Store conversation messages
node_1 = htm.remember(
  "HTM provides intelligent memory management for LLM-based applications"
)

node_2 = htm.remember(
  "The two-tier architecture includes working memory and long-term storage"
)

node_3 = htm.remember(
  "Can you explain how the working memory eviction algorithm works?"
)

puts "✓ Remembered 3 conversation messages (nodes #{node_1}, #{node_2}, #{node_3})"
```

### Checking Tags and Embeddings

`examples_helper.rb` sets the `:inline` job backend, so the embedding and tag jobs have finished by the time `remember` returns; with the `:fiber` or `:active_job` backend they arrive a moment later.

```ruby
[node_1, node_2, node_3].each do |node_id|
  node = HTM::Models::Node[node_id]
  puts "Node #{node_id}: #{node.tags.map(&:name).join(', ')}"
  puts "  embedding: #{node.embedding_dimension} dimensions" if node.embedding
end
```

### Comparing Search Strategies

```ruby
# 1. Full-text search (doesn't require embeddings)
fulltext_memories = htm.recall("memory", strategy: :fulltext, limit: 3)

# 2. Vector search (requires embeddings)
vector_memories = htm.recall("intelligent memory system", strategy: :vector, limit: 3)

# 3. Hybrid search (combines both)
hybrid_memories = htm.recall("working memory architecture", strategy: :hybrid, limit: 3)

# Each returns an array of content strings
fulltext_memories.each { |content| puts "  - #{content[0..60]}..." }
```

## Example Output

```
=== HTM Full-Featured Example Application ===
Environment: examples
Database: htm_examples
Job Backend: inline
Models: config (HTM's configuration)
Database configured: htm_examples

Configuring HTM with RubyLLM...
✓ Configured with LM Studio:
  - Embeddings: text-embedding-nomic-embed-text-v1.5
  - Tags: google/gemma-3-4b
  - LM Studio URL: http://localhost:1234/v1

Checking LM Studio connection...
✓ LM Studio server is running

Initializing HTM...

Remembering example conversation...
✓ Remembered 3 conversation messages (nodes 1, 2, 3)

--- Generated Tags ---
Node 1:
  - ai:memory-management
  - software:architecture
Node 2:
  - architecture:two-tier
  - memory:working
  - memory:long-term
Node 3:
  - algorithm:eviction
  - memory:working

--- Embedding Status ---
Node 1: ✓ Generated (768 dimensions)
Node 2: ✓ Generated (768 dimensions)
Node 3: ✓ Generated (768 dimensions)

--- Recall Strategies Comparison ---

1. Full-text Search for 'memory':
Found 3 memories:
  - HTM provides intelligent memory management for LLM-based...
  - The two-tier architecture includes working memory and...
  - Can you explain how the working memory eviction algorit...

2. Vector Search for 'intelligent memory system':
Found 3 memories:
  - HTM provides intelligent memory management for LLM-based...
  - The two-tier architecture includes working memory and...
  - Can you explain how the working memory eviction algorit...

3. Hybrid Search for 'working memory architecture':
Found 3 memories:
  - The two-tier architecture includes working memory and...
  - Can you explain how the working memory eviction algorit...
  - HTM provides intelligent memory management for LLM-based...
...
```

Log lines (the app logs at INFO) are left out above; the tags, ids and orderings vary from run to run.

## HTM Core API Summary

```ruby
# 1. Remember - Store information
htm.remember(content, tags: [], metadata: {})
# - Stores in long-term memory
# - Adds to working memory for immediate use
# - Generates embeddings and tags in background
# - occurred_at:/valid_from: record when it happened and held true

# 2. Recall - Retrieve relevant memories
htm.recall(topic, timeframe:, strategy:, limit:)
# - Strategies: :fulltext, :vector, :hybrid
# - timeframe: filters on when it happened; as_of: on what was true then
# - Results added to working memory

# 3. Forget - Delete a memory
htm.forget(node_id)                           # Soft delete (default); htm.restore(node_id) undoes it
htm.forget(node_id, soft: false, confirm: :confirmed)  # Permanent
```

## See Also

- [Basic Usage Example](basic-usage.md)
- [LLM Configuration Example](llm-configuration.md)
- [Search Strategies Guide](../guides/search-strategies.md)
