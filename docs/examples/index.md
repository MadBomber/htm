# Examples

HTM includes working example programs that demonstrate various features and integration patterns. These examples show real-world usage patterns and can serve as templates for your own applications.

## Running Examples

The example programs live in [`examples/`](https://github.com/madbomber/htm/tree/main/examples) and always run against the `htm_examples` database: `examples/examples_helper.rb` sets `HTM_ENV=examples` and points `HTM_DATABASE__URL` at `htm_examples` (it refuses to run against a URL that is not an examples database). Set that database up once:

```bash
asgard examples setup     # create htm_examples and its schema
```

Then run any example from the repository root:

```bash
ruby examples/01_basic_usage.rb     # or ./examples/01_basic_usage.rb
asgard examples basic               # same as `asgard examples`
asgard examples timeframe_demo      # examples/05_timeframe_demo.rb
asgard examples entities_demo       # examples/13_entities_demo.rb
asgard examples narrowing_demo      # examples/16_narrowing_demo.rb
asgard examples pubmed --limit 3    # examples/14_pubmed_rss, in htm_pubmed
asgard examples pubmed_graph        # examples/15_pubmed_graph, draws htm_pubmed
asgard examples pubmed_atlas        # the same database in the browser, http://127.0.0.1:4715
asgard examples all                 # 01, 03, 04, 05 and 13 in turn
asgard examples status              # connection and table counts
asgard examples reset               # drop the tables and set the schema up again
```

The Sinatra app (`08_sinatra_app`) and the Rails app (`12_rails_app`) are no longer in `examples/`; their pages say where to find them. [`examples/README.md`](https://github.com/madbomber/htm/blob/main/examples/README.md) describes every example.

## Available Examples

### Core Usage

| Example | Description |
|---------|-------------|
| [Basic Usage](basic-usage.md) | Core HTM operations: remember and recall |
| [LLM Configuration](llm-configuration.md) | Configure providers, custom embeddings, and tag extractors |
| [File Loading](file-loading.md) | Load markdown files with frontmatter and chunking |
| [Config Files](config-files.md) | Layered configuration with source tracing |
| [Standalone App](standalone-app.md) | Full workflow comparing search strategies |

### Advanced Features

| Example | Description |
|---------|-------------|
| [Timeframes](timeframes.md) | Timeframe inputs, event time, `time_axis` and `as_of` |
| [Named Entities](entities.md) | Entity extraction, recall by entity, merging names and entity timelines |
| [Narrowing a search](https://github.com/madbomber/htm/blob/main/examples/README.md#16_narrowing_demorb) | `count`, `facets`, pages that only look, and documents stored as several memories, without a model |
| [PubMed RSS](https://github.com/madbomber/htm/blob/main/examples/README.md#14_pubmed_rss) | Remember the articles of an RSS feed, with biomedical entities, in a database of its own |
| [PubMed graph](https://github.com/madbomber/htm/blob/main/examples/README.md#15_pubmed_graph) | Draw everything in that database as a force-directed graph, in one HTML page |
| [PubMed Atlas](https://github.com/madbomber/htm/blob/main/examples/15_pubmed_graph/README.md) | Explore that database in the browser: graph, knowledge graph, charts, search, and robots that answer with citations |
| [Robot Groups](robot-groups.md) | Multi-robot coordination with shared memory |
| [MCP Client](https://madbomber.github.io/htm-cli/mcp/client-example/) | Interactive AI chat with memory tools |
| [Telemetry](telemetry.md) | Prometheus metrics and Grafana visualization |

### Web Frameworks

| Example | Description |
|---------|-------------|
| [Sinatra App](sinatra-integration.md) | Web app with Sidekiq background jobs and a JSON API |
| [Rails App](rails-integration.md) | Rails 8 app with memories, search, tags, files and chat |

## Quick Reference

### Basic Operations

```ruby
# Initialize HTM
htm = HTM.new(robot_name: "My Robot")

# Remember information
node_id = htm.remember("PostgreSQL supports vector search via pgvector.")

# Recall memories
results = htm.recall("database features", strategy: :hybrid, limit: 5)

# Forget a memory
htm.forget(node_id)
```

### Configuration

```ruby
HTM.configure do |config|
  # Use any RubyLLM-supported provider
  config.embedding.provider = :gemini  # or :lms, :openai, etc.
  config.embedding.model = 'text-embedding-004'  # 768 dimensions

  config.tag.provider = :openai
  config.tag.model = 'gpt-4o-mini'
end
```

Embeddings are stored as `sparsevec`, whose index allows at most 1,000 non-zero values, so embedding models with more than 1,000 dimensions (such as OpenAI's 1536-dimension `text-embedding-3-small`) are rejected.

### File Loading

```ruby
# Load markdown files into memory
htm.load_file("docs/guide.md")
htm.load_directory("docs/", pattern: "**/*.md")

# Query nodes from a file
nodes = htm.nodes_from_file("docs/guide.md")
```

## Prerequisites

Most examples require:

1. **PostgreSQL** with pgvector extension
2. **LLM Provider** - LM Studio (default), OpenAI, Anthropic, etc.
3. **Ruby 4.0+** and `bundle install` in the repository

### LM Studio Setup (Default Provider)

```bash
# Install LM Studio from https://lmstudio.ai (it ships the `lms` CLI)

# Start the local server (http://localhost:1234/v1)
lms server start

# Download required models
lms get nomic-embed-text-v1.5   # For embeddings
lms get google/gemma-3-4b       # For tag extraction

# Verify the server is up
curl http://localhost:1234/v1/models
```

Load the models before running HTM with a concurrent job backend (`ruby examples/00_lms_setup.rb` does it, or `lms load <model>`): LM Studio's "Only Keep Last JIT Loaded Model" setting (Developer > Server Settings, on by default) keeps one on-demand model at a time, so the embedding and tag jobs unload each other's model ("Model is unloaded"). Models loaded with `lms load` stay loaded.

### Using Cloud Providers

```bash
# OpenAI
export HTM_PROVIDERS__OPENAI__API_KEY="your-key"

# Anthropic
export HTM_PROVIDERS__ANTHROPIC__API_KEY="your-key"

# Google Gemini
export HTM_PROVIDERS__GEMINI__API_KEY="your-key"
```

## See Also

- [Getting Started Guide](../getting-started/quick-start.md)
- [API Reference](../api/htm.md)
- [Architecture Overview](../architecture/overview.md)
