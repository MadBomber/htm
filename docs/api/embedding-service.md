# EmbeddingService Class

Client-side embedding generation service for HTM.

## Overview

`HTM::EmbeddingService` turns text into vector embeddings before database insertion. It wraps the configured embedding generator (`HTM.configuration.embedding_generator`), which calls RubyLLM, and adds response validation, dimension handling, storage formatting and circuit-breaker protection.

Embedding providers available through RubyLLM:

- **LM Studio** (`:lms`) - Local OpenAI-compatible server (default)
- **Gemini** - Google's embedding models
- **OpenAI** - reachable, but its embedding models have more than 1,000 dimensions and are rejected (see below)
- **Azure** - Azure OpenAI deployments
- **Bedrock** - AWS Bedrock models
- **HuggingFace**, **OpenRouter**, **DeepSeek** - Hosted embedding APIs

The chat-only providers (`:anthropic`, `:apfel`, `:claude_code`, `:codex`, `:copilot`) can be used for tag and proposition extraction but cannot produce embeddings.

**Architecture:**
- Ruby application generates embeddings via RubyLLM
- RubyLLM handles provider-specific API calls
- Embeddings are stored unpadded as a pgvector `sparsevec(2000)`: only non-zero values are written, so a 768-dimension embedding takes no space for the other 1,232 positions
- The sparsevec HNSW index accepts at most 1,000 non-zero values per vector (`HTM::SqlBuilder::MAX_SPARSE_NONZERO`), so dense models with more than 1,000 dimensions (e.g. OpenAI's 1536-dimension `text-embedding-3-small`) are rejected with `HTM::EmbeddingError`
- `GenerateEmbeddingJob` calls the service in the background after a node is saved (ADR-016)

## Class Definition

```ruby
class HTM::EmbeddingService
  def self.generate(text, role: :document) # => Hash
  def self.validate_embedding!(embedding)
  def self.truncate_embedding(embedding) # => Array<Float>
  def self.format_for_storage(embedding) # => String
  def self.max_dimension               # => Integer
  def self.circuit_breaker             # => HTM::CircuitBreaker
  def self.reset_circuit_breaker!
end
```

All methods are class methods; there is no instance to construct. The provider and model come from HTM's global configuration.

## Configuration

```ruby
HTM.configure do |config|
  config.embedding.provider = :lms                                  # default
  config.embedding.model    = 'text-embedding-nomic-embed-text-v1.5' # default, 768 dimensions
  config.embedding.dimensions = 768                                # informational; not sent to the provider
  config.embedding.max_dimension = 2000                            # default; truncation limit
end
```

Or via environment variables:

```bash
export HTM_EMBEDDING__PROVIDER=gemini
export HTM_EMBEDDING__MODEL=text-embedding-004
export HTM_EMBEDDING__DIMENSIONS=768
```

The model's own output size decides the dimension; `embedding.dimensions` records it (the MCP config resource shows it) but is not passed to the provider.

---

## Class Methods

### `generate(text, role: :document)` {: #generate }

Generate, validate and format an embedding for text.

```ruby
HTM::EmbeddingService.generate(text, role: :document) → Hash
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `text` | String | Text to embed |
| `role` | Symbol | `:document` (default) for text that is stored or compared with stored text, `:query` for text searched for. It decides the [task prefix](../guides/configuration.md#task-prefixes) put before the text |

#### Returns

`Hash`:

| Key | Type | Description |
|-----|------|-------------|
| `:embedding` | Array<Float> | Embedding as returned by the provider (truncated if over the max) |
| `:dimension` | Integer | Its dimension |
| `:storage_embedding` | String | pgvector sparsevec literal, e.g. `"{1:0.1,2:0.2}/2000"` |

#### Raises

- `HTM::EmbeddingError` - If the provider call fails, the response is invalid, or it has more than 1,000 non-zero values
- `HTM::CircuitBreakerOpenError` - If the circuit breaker is open (after `circuit_breaker.failure_threshold` failures, default 5; it retries after `reset_timeout`, default 60 seconds)

#### Examples

```ruby
result = HTM::EmbeddingService.generate("PostgreSQL with TimescaleDB")
result[:dimension]        # => 768 (text-embedding-nomic-embed-text-v1.5)
result[:embedding].first(3) # => [0.023, -0.441, 0.182]
```

**Error handling:**

```ruby
begin
  HTM::EmbeddingService.generate("some text")
rescue HTM::CircuitBreakerOpenError
  # Provider has failed repeatedly; wait for the reset timeout
rescue HTM::EmbeddingError => e
  warn "Embedding failed: #{e.message}"
  # For LM Studio: check the server with `curl http://localhost:1234/v1/models`
  # For cloud providers: check the API key is set correctly
end
```

---

### `generate_batch(texts, role: :document)` {: #generate_batch }

Embeds several texts and returns one Hash per text, in order, each as `generate` returns it. Every text gets the [task prefix](../guides/configuration.md#task-prefixes) of `role`, as in `generate`. When the generator answers `batch` (the default one does), this is one request and one call for the circuit breaker; otherwise `generate` is called for each text.

Raises `HTM::EmbeddingError` when the request fails, or when a vector is missing or invalid; no result of the batch is returned then.

### `batches?` {: #batches }

Returns true when the configured `embedding_generator` answers `batch`.

### `validate_embedding!(embedding)` {: #validate_embedding }

Raises `HTM::EmbeddingError` unless the value is a non-empty Array of finite numbers.

### `truncate_embedding(embedding)` {: #truncate_embedding }

Cuts an embedding down to `max_dimension` values, logging a warning when values are dropped. Shorter embeddings are returned unchanged.

### `format_for_storage(embedding)` {: #format_for_storage }

Formats an embedding as a pgvector sparsevec literal with 1-based positions and zeros dropped, e.g. `[0.1, 0.0, 0.3]` becomes `"{1:0.1,3:0.3}/2000"`. Delegates to `HTM::SqlBuilder.sanitize_embedding`, raising `HTM::EmbeddingError` instead of `ArgumentError`.

### `max_dimension` {: #max_dimension }

Returns `HTM.configuration.max_embedding_dimension` (`embedding.max_dimension`, default 2000), capped at the column's declared dimension (`HTM::SqlBuilder::MAX_EMBEDDING_DIMENSION`).

### `circuit_breaker` / `reset_circuit_breaker!` {: #circuit_breaker }

Access or reset the circuit breaker that guards embedding calls. Thresholds come from the `circuit_breaker` config section (`failure_threshold: 5`, `reset_timeout: 60`, `half_open_max_calls: 3`).

---

## Embedding Providers

HTM uses RubyLLM which supports multiple providers. Choose based on your requirements for privacy, cost, and quality.

### LM Studio (Default)

Local, OpenAI-compatible model server. HTM talks to it through the `:lms` provider from the `ruby_llm-providers-lms` gem, which HTM requires automatically.

**Installation:**

```bash
# Install LM Studio from https://lmstudio.ai (it ships the `lms` CLI)

# Download the embedding model
lms get nomic-embed-text-v1.5

# Start the server (http://localhost:1234/v1)
lms server start

# Verify
curl http://localhost:1234/v1/models
```

LM Studio loads a model on its first request; `lms load <model>` preloads it and `lms ls` lists what is downloaded.

**Models:**

| Model id | Dimensions | Use Case |
|----------|------------|----------|
| `text-embedding-nomic-embed-text-v1.5` | 768 | General-purpose (default) |

Any embedding model you download in LM Studio works; use the id shown by `curl http://localhost:1234/v1/models` (LM Studio ids have no `:latest` suffix) and set `embedding.dimensions` to match.

**Configuration:**

```ruby
HTM.configure do |config|
  config.embedding.provider = :lms
  config.embedding.model = 'text-embedding-nomic-embed-text-v1.5'
end
```

The server URL defaults to `http://localhost:1234/v1`. Override it with `providers.lms.url` in `htm.yml` or `HTM_PROVIDERS__LMS__URL`; set `HTM_PROVIDERS__LMS__API_KEY` only if your server requires a key.

**Advantages:**
- Free (no API costs)
- Private (data never leaves your machine)
- Fast (local generation)
- Works offline

**Disadvantages:**
- Requires local installation
- Uses local compute resources

---

### OpenAI

OpenAI's embedding models cannot be used for HTM embeddings:

| Model | Dimensions | Result |
|-------|------------|--------|
| `text-embedding-3-small` | 1536 | Rejected: more than 1,000 non-zero values |
| `text-embedding-3-large` | 3072 | Truncated to `max_dimension` (2000), then rejected for the same reason |

`generate` raises `HTM::EmbeddingError` for them, and `GenerateEmbeddingJob` leaves the node without an embedding. HTM does not ask the provider for shortened embeddings. OpenAI chat models still work for tag and proposition extraction:

```bash
export HTM_PROVIDERS__OPENAI__API_KEY="sk-..."
```

```ruby
HTM.configure do |config|
  config.tag.provider = :openai
  config.tag.model = 'gpt-4o-mini'
end
```

---

### Other Providers

**Gemini:**
```bash
export HTM_PROVIDERS__GEMINI__API_KEY="..."
```
```ruby
HTM.configure do |config|
  config.embedding.provider = :gemini
  config.embedding.model = 'text-embedding-004'
end
```

Use a model with at most 1,000 dimensions with any provider.

**Azure OpenAI:**
```bash
export HTM_PROVIDERS__AZURE__API_KEY="..."
export HTM_PROVIDERS__AZURE__ENDPOINT="https://your-resource.openai.azure.com"
```

**AWS Bedrock:**
```bash
export HTM_PROVIDERS__BEDROCK__ACCESS_KEY="..."
export HTM_PROVIDERS__BEDROCK__SECRET_KEY="..."
export HTM_PROVIDERS__BEDROCK__REGION="us-east-1"
```

**DeepSeek:**
```bash
export HTM_PROVIDERS__DEEPSEEK__API_KEY="..."
```

See the [RubyLLM documentation](https://rubyllm.com/) for complete provider configuration.

---

## Error Handling

### Common Errors

**LM Studio server not running:**

```bash
# Error: Failed to open TCP connection to localhost:1234
# Solution: start the server
lms server start
```

**API key missing (cloud providers):**

```ruby
# Error: API key not set
# Solution: Set the environment variable before HTM reads its configuration
ENV['HTM_PROVIDERS__OPENAI__API_KEY'] = 'sk-...'     # For OpenAI
ENV['HTM_PROVIDERS__GEMINI__API_KEY'] = '...'        # For Gemini
```

**Model not found (LM Studio):**

```bash
# Error: model not found
# Solution: download the model, then confirm its id
lms get nomic-embed-text-v1.5
curl http://localhost:1234/v1/models
```

### Exception Types

![HTM Exception Hierarchy](../assets/images/exception-hierarchy.svg)

---

## Performance

### Latency Benchmarks

Indicative figures:

| Provider | Model | Latency (P50) | Latency (P95) | Cost per 1K embeds |
|----------|-------|---------------|---------------|---------------------|
| LM Studio | text-embedding-nomic-embed-text-v1.5 | 20ms | 40ms | Free |
| Gemini | text-embedding-004 | 50ms | 90ms | Varies |

**Factors affecting latency:**
- Network latency (local providers vs cloud)
- Text length (longer text = more tokens = slower)
- Model size (larger models = slower)
- System load (CPU/GPU utilization)
- First request to LM Studio includes JIT model loading

Sending several texts in one request (`generate_batch`) saves the overhead of the separate requests. Measured with LM Studio and `text-embedding-nomic-embed-text-v1.5` on an M2 Max, one sentence per text, median of five:

| Texts | One request | One request per text |
|-------|-------------|----------------------|
| 3 | 31 ms | 38 ms |
| 10 | 82 ms | 101 ms |
| 30 | 228 ms | 371 ms |

### Optimization Tips

```ruby
# Local - LM Studio (default, recommended for development)
HTM.configure { |c| c.embedding.model = 'text-embedding-nomic-embed-text-v1.5' }

# Hosted - Gemini (768 dimensions)
HTM.configure do |c|
  c.embedding.provider = :gemini
  c.embedding.model = 'text-embedding-004'
  c.embedding.dimensions = 768
end
```

---

## Integration with HTM

### Embedding Generation Flow

```mermaid
sequenceDiagram
    participant App as Application
    participant HTM as HTM
    participant Job as GenerateEmbeddingJob
    participant ES as EmbeddingService
    participant LLM as LLM Provider (via RubyLLM)
    participant DB as PostgreSQL

    App->>HTM: remember(content)
    HTM->>DB: INSERT node (no embedding yet)
    HTM->>App: node_id
    HTM->>Job: enqueue
    Job->>ES: generate(content)
    ES->>LLM: embed
    LLM->>ES: embedding vector
    ES->>Job: Hash (embedding + storage format)
    Job->>DB: UPDATE node embedding
```

### Query Embedding

Search queries also generate embeddings:

```ruby
results = htm.recall(
  "database performance",
  timeframe: "last week",
  strategy: :vector
)

# Internally:
# 1. HTM.embed_query("database performance") -> EmbeddingService.generate(text, role: :query)
# 2. SQL vector search using the embedding
# 3. Return similar nodes
```

---

## Examples

### Basic Usage

```ruby
require 'htm'

text = "PostgreSQL with TimescaleDB handles time-series data efficiently"
result = HTM::EmbeddingService.generate(text)

puts "Embedding dimensions: #{result[:dimension]}"
puts "First 5 values: #{result[:embedding].first(5)}"
```

### Switching Providers

```ruby
# Development (LM Studio)
HTM.configure do |config|
  config.embedding.provider = :lms
  config.embedding.model = 'text-embedding-nomic-embed-text-v1.5'
end

# Hosted (Gemini)
HTM.configure do |config|
  config.embedding.provider = :gemini
  config.embedding.model = 'text-embedding-004'
  config.embedding.dimensions = 768
end

# Same interface regardless of provider
HTM::EmbeddingService.generate("test")
```

### Custom Embedding Generator

```ruby
HTM.configure do |config|
  config.embedding_generator = ->(text) { MyEmbedder.embed(text) } # must return Array<Numeric>
end
```

A generator that also has a `batch(texts)` method, returning one vector per text in order, is given the propositions of a memory together. One without it gets a call per text.

---

## See Also

- [HTM API](htm.md) - Main HTM class
- [LongTermMemory API](long-term-memory.md) - Storage layer
- [ADR-003: Default Embedding Provider](../architecture/adrs/003-ollama-embeddings.md) - Original (historical) decision for defaults
- [RubyLLM Documentation](https://rubyllm.com/) - Multi-provider LLM interface
- [LM Studio Documentation](https://lmstudio.ai/docs) - Local LLM provider
