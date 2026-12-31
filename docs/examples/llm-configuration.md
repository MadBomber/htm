# LLM Configuration Example

This example demonstrates the various ways to configure LLM providers for embeddings and tag extraction in HTM.

**Source:** [`examples/03_custom_llm_configuration.rb`](https://github.com/madbomber/htm/blob/main/examples/03_custom_llm_configuration.rb)

## Overview

HTM uses RubyLLM for multi-provider LLM support. This example shows:

- Using default configuration (LM Studio)
- Custom lambda-based embeddings and tags
- Service object integration
- Mixed configuration patterns
- Provider-specific settings
- Custom generators in use by `htm.remember`

The custom generators return random 768-dimension vectors (512 in the mixed example) and fixed tags, so only the first part talks to a model provider.

## Running the Example

```bash
ruby examples/03_custom_llm_configuration.rb
# or, with the other standalone examples
asgard examples all
```

## Configuration Patterns

### Default Configuration (LM Studio)

```ruby
HTM.configure  # Uses defaults from config files

htm = HTM.new(robot_name: "DefaultBot")
puts "  Embedding provider: #{HTM.configuration.embedding_provider}"
puts "  Embedding model: #{HTM.configuration.embedding_model}"
# With the bundled defaults:
#   lms / text-embedding-nomic-embed-text-v1.5 for embeddings
#   lms / google/gemma-3-4b for tag extraction
```

### Custom Lambda Functions

```ruby
HTM.configure do |config|
  # Custom embedding generator: must return Array<Float>
  config.embedding_generator = lambda do |text|
    Array.new(768) { rand }  # stands in for your embedding service
  end

  # Custom tag extractor: must return Array<String>
  config.tag_extractor = lambda do |text, existing_ontology|
    ['custom:tag:example', 'test:automated']
  end
end

embedding = HTM.embed("This is a test message")             # 768 dimensions
tags = HTM.extract_tags("PostgreSQL is a powerful database", existing_ontology: ['database:sql'])
```

### Service Object Pattern

```ruby
class MyAppLLMService
  def self.embed(text)
    # Integrate with LangChain, LlamaIndex, or custom infrastructure
    # Returns embedding vector as Array<Float>
    Array.new(768) { rand }  # sparsevec allows at most 1,000 non-zero values
  end

  def self.extract_tags(text, ontology)
    # Returns array of hierarchical tag strings
    ['app:feature:memory', 'app:component:llm']
  end
end

HTM.configure do |config|
  config.embedding_generator = ->(text) { MyAppLLMService.embed(text) }
  config.tag_extractor = ->(text, ontology) { MyAppLLMService.extract_tags(text, ontology) }
end
```

### Mixed Configuration

Use custom embedding with default tag extraction:

```ruby
HTM.configure do |config|
  config.reset_to_defaults  # back to the RubyLLM generators for both

  # Then override just embedding; tags still use tag.provider and tag.model
  config.embedding_generator = ->(text) { Array.new(512) { rand } }
end
```

### Provider Configuration

```ruby
HTM.configure do |config|
  config.embedding.provider = :lms
  config.embedding.model = 'text-embedding-nomic-embed-text-v1.5'
  config.embedding.dimensions = 768

  config.tag.provider = :lms
  config.tag.model = 'google/gemma-3-4b'

  config.providers.lms.url = ENV['HTM_PROVIDERS__LMS__URL'] || 'http://localhost:1234/v1'

  # Go back to the default (RubyLLM) generators so these settings take effect
  config.reset_to_defaults
end
```

Other providers are set the same way, for example `config.tag.provider = :anthropic` with `config.tag.model = 'claude-3-haiku-20240307'` and `config.providers.openai.api_key = ENV['OPENAI_API_KEY']`.

## Supported Providers

HTM uses RubyLLM plus the `ruby_llm-providers-*` gems (installed with HTM and required automatically), which support:

| Provider | Embedding Models | Chat Models |
|----------|-----------------|-------------|
| LM Studio, `:lms` (default) | `text-embedding-nomic-embed-text-v1.5` (768-dim) | `google/gemma-3-4b`, `qwen/qwen3-4b`, `openai/gpt-oss-20b` |
| OpenAI | - (its 1536- and 3072-dim models exceed the limit) | `gpt-4o-mini`, `gpt-4o` |
| Anthropic | - | `claude-3-haiku`, `claude-3-sonnet` |
| Google Gemini | `text-embedding-004` (768-dim) | `gemini-1.5-flash`, `gemini-1.5-pro` |
| Azure OpenAI | - (as OpenAI) | Same as OpenAI |
| HuggingFace | Various | Various |
| AWS Bedrock | Titan, Cohere | Claude, Llama |
| DeepSeek | - | `deepseek-chat` |
| apfel, `:apfel` | - | Apple on-device Foundation Models |
| Claude Code / Codex / Copilot, `:claude_code` / `:codex` / `:copilot` | - | CLI-backed; suitable for tag and proposition extraction |

Embeddings are stored as `sparsevec`, whose index allows at most 1,000 non-zero values, so embedding models with more than 1,000 dimensions are rejected. The chat-only providers (`apfel`, `claude_code`, `codex`, `copilot`) cannot generate embeddings; pair them with an embedding provider such as `:lms` or `:gemini`.

## Environment Variables

```bash
# LM Studio (default)
export HTM_PROVIDERS__LMS__URL="http://localhost:1234/v1"

# OpenAI
export HTM_PROVIDERS__OPENAI__API_KEY="sk-..."
export HTM_PROVIDERS__OPENAI__ORGANIZATION="org-..."

# Anthropic
export HTM_PROVIDERS__ANTHROPIC__API_KEY="sk-ant-..."

# Google Gemini
export HTM_PROVIDERS__GEMINI__API_KEY="..."

# Azure OpenAI
export HTM_PROVIDERS__AZURE__API_KEY="..."
export HTM_PROVIDERS__AZURE__ENDPOINT="https://....openai.azure.com/"
```

## Integration with HTM Operations

When you call `htm.remember()`, HTM's embedding and tag jobs call your configured generators (as `HTM.embed` and `HTM.extract_tags` do). A custom `embedding_generator` gets the bare text, without a [task prefix](../guides/configuration.md#task-prefixes), unless you set one:

```ruby
HTM.configure do |config|
  config.embedding_generator = ->(text) {
    puts "  → Embedding: #{text[0..40]}..."
    Array.new(768) { rand }
  }

  config.tag_extractor = ->(text, ontology) {
    puts "  → Tagging: #{text[0..40]}..."
    ['example:ruby:gem', 'memory:llm']
  }
end

htm = HTM.new(robot_name: "IntegrationBot")

# This triggers your custom generators (immediately, with the examples' inline job backend)
node_id = htm.remember("PostgreSQL with pgvector enables efficient vector similarity search")
```

## See Also

- [Basic Usage Example](basic-usage.md)
- [Configuration Guide](../guides/configuration.md)
- [EmbeddingService API](../api/embedding-service.md)
