# Sinatra Integration Example

A Sinatra web application demonstrating HTM integration with Sidekiq for background job processing.

**Source:** [`examples/08_sinatra_app/`](https://github.com/madbomber/htm/tree/85ec0fc5/examples/08_sinatra_app). The app is no longer in the current tree; this page describes its last version there, commit `85ec0fc5`.

## Overview

The Sinatra example demonstrates:

- HTM integration with Sinatra using the `register_htm` helper
- Session-based robot identification
- RESTful API endpoints for memory operations, including event time (`occurred_at`), `timeframe`, `time_axis` and `as_of`
- Sidekiq for background embedding and tag generation
- An HTML page with forms for remember and recall, statistics, and the tag tree

## Prerequisites

```bash
# The htm_examples database (the app loads examples/examples_helper.rb,
# which points HTM at it)
asgard examples setup

# Redis for Sidekiq
export REDIS_URL="redis://localhost:6379/0"

# LM Studio for embeddings and tags (install from https://lmstudio.ai)
lms server start
lms get nomic-embed-text-v1.5
lms get google/gemma-3-4b
```

## Setup

The app has its own Gemfile (Sinatra 3, Puma, Sidekiq 7, and HTM from the repository checkout):

```bash
git checkout 85ec0fc5   # the last commit with the app
cd examples/08_sinatra_app

# Install dependencies
bundle install
```

## Running

```bash
bundle exec ruby app.rb
```

Then open http://localhost:4567 in your browser.

Because Sidekiq is loaded, `register_htm` sets the `:sidekiq` job backend, and each new memory's embedding and tag jobs are pushed to Redis on the `htm` queue. Embeddings and tags appear only once a Sidekiq process works that queue.

## Code Walkthrough

### HTM Registration

```ruby
require 'sinatra'
require 'sinatra/json'
require 'sidekiq'
require 'securerandom'
require_relative '../examples_helper'
require_relative '../../lib/htm/integrations/sinatra'

class HTMApp < Sinatra::Base
  # Register HTM with automatic configuration
  # (the :sidekiq job backend when Sidekiq is loaded, :thread otherwise)
  register_htm

  # Enable sessions for robot identification
  enable :sessions
  set :session_secret, ENV.fetch('SESSION_SECRET', SecureRandom.hex(64))
end
```

### Request Initialization

```ruby
before do
  # Use session ID as robot identifier
  robot_name = session[:robot_id] ||= SecureRandom.uuid[0..7]
  init_htm(robot_name: "web_user_#{robot_name}")

  # Set content type for API responses
  content_type :json if request.path.start_with?('/api/')
end
```

### API Endpoints

```ruby
# Remember information
post '/api/remember' do
  content = params[:content]

  unless content && !content.empty?
    halt 400, json(error: 'Content is required')
  end

  # occurred_at is optional: "yesterday", "2026-03-03", "last Tuesday".
  # Without it HTM reads a time from the content, else uses now.
  node_id = remember(content, **time_options(occurred_at: params[:occurred_at]))
  node = HTM::Models::Node[node_id]

  json(
    status: 'ok',
    node_id: node_id,
    occurred_at: node.occurred_at&.iso8601,
    time_source: node.time_source,
    message: 'Memory stored. Embedding and tags are being generated in background.'
  )
rescue HTM::ValidationError, ArgumentError => e
  halt 400, json(error: e.message)
end

# Recall memories
get '/api/recall' do
  topic = params[:topic]
  limit = (params[:limit] || 10).to_i
  strategy = (params[:strategy] || 'hybrid').to_sym
  time_axis = params[:time_axis].to_s.empty? ? :event : params[:time_axis].to_sym

  # ... 400 for a missing topic or an unknown strategy ...

  memories = recall(topic, limit:, strategy:, time_axis:, raw: true,
                           **time_options(timeframe: timeframe_param(params[:timeframe]), as_of: params[:as_of]))

  json(
    status: 'ok',
    count: memories.length,
    timeframe: params[:timeframe].to_s.empty? ? 'all time' : params[:timeframe],
    time_axis: time_axis,
    as_of: params[:as_of].to_s.empty? ? nil : params[:as_of],
    memories: memories.map { |m| format_memory(m) }
  )
end
```

`time_options` drops blank values, and `timeframe_param` turns `"auto"` into `:auto` (take the timeframe from the topic).

## API Reference

### POST /api/remember

Store information in memory.

**Parameters:**
- `content` (required) - The text content to remember
- `occurred_at` (optional) - When it happened: `yesterday`, `2026-03-03`, `last Tuesday`. Without it HTM reads a time from the content, else uses the time it was stored.

**Response:**
```json
{
  "status": "ok",
  "node_id": 42,
  "occurred_at": "2026-12-04T00:00:00-06:00",
  "time_source": "stated",
  "message": "Memory stored. Embedding and tags are being generated in background."
}
```

### GET /api/recall

Recall memories matching a topic.

**Parameters:**
- `topic` (required) - Search topic
- `limit` (optional) - Max results (default: 10)
- `strategy` (optional) - Search strategy: `vector`, `fulltext`, or `hybrid` (default: hybrid)
- `timeframe` (optional) - Natural language (`last week`, `yesterday`) or `auto` to take it from the topic; blank for all time
- `time_axis` (optional) - `event` (default: when the memory happened) or `recorded` (when it was stored)
- `as_of` (optional) - Keep only memories that were true at that moment (`2025-01-01`, `1 year ago`)

**Response:**
```json
{
  "status": "ok",
  "count": 1,
  "timeframe": "last week",
  "time_axis": "event",
  "as_of": null,
  "memories": [
    {
      "id": 42,
      "content": "PostgreSQL supports vector search via pgvector...",
      "created_at": "...",
      "occurred_at": "...",
      "token_count": 9,
      "similarity": 0.8123,
      "tag_depth_score": 0.0,
      "rrf_score": 0.0325
    }
  ]
}
```

The three scores appear only for hybrid search results. `tag_depth_score` is 0.0 when none of the memory's tags match the query.

### GET /api/stats

Get memory statistics.

**Response:**
```json
{
  "status": "ok",
  "stats": {
    "total_nodes": 150,
    "nodes_with_embeddings": 148,
    "nodes_with_tags": 140,
    "total_tags": 42,
    "current_robot": { "id": 5, "name": "web_user_1a2b3c4d", "nodes": 12 }
  }
}
```

### GET /api/tags

The tag hierarchy as a nested tree (`HTM::Models::Tag.tree`).

**Response:**
```json
{
  "status": "ok",
  "count": 42,
  "tree": { "database": { "postgresql": {} } }
}
```

### GET /api/health

```json
{
  "status": "ok",
  "job_backend": "sidekiq",
  "database": true,
  "timestamp": "2026-12-05T09:00:00-06:00"
}
```

## Sidekiq Configuration

```ruby
require 'sidekiq'

Sidekiq.configure_server do |config|
  config.redis = { url: ENV.fetch('REDIS_URL', 'redis://localhost:6379/0') }
end

Sidekiq.configure_client do |config|
  config.redis = { url: ENV.fetch('REDIS_URL', 'redis://localhost:6379/0') }
end
```

With the `:sidekiq` backend HTM enqueues each background job (`GenerateEmbeddingJob`, `GenerateTagsJob`, `GeneratePropositionsJob`, `GenerateRelationshipsJob`) as an `HTM::Jobs::SidekiqRunner` job on the `htm` queue, with the HTM job's class name and its arguments; the worker loads the runner by name and runs that job. A temporary failure is retried up to 5 times, the first time once the circuit breaker lets calls through again; see [When a job fails](../guides/adding-memories.md#when-a-job-fails).

## Environment Variables

| Variable | Default | Description |
|----------|---------|-------------|
| `REDIS_URL` | `redis://localhost:6379/0` | Redis URL for Sidekiq |
| `HTM_PROVIDERS__LMS__URL` | `http://localhost:1234/v1` | LM Studio server URL |
| `SESSION_SECRET` | (random) | Session encryption secret |

The database is always `htm_examples`: `examples_helper.rb` sets `HTM_DATABASE__URL` and refuses one that does not name an examples database.

## Testing with curl

```bash
# Remember something
curl -X POST http://localhost:4567/api/remember \
  -d "content=PostgreSQL supports vector similarity search"

# Remember something that happened earlier
curl -X POST http://localhost:4567/api/remember \
  -d "content=Deployed billing v2" -d "occurred_at=yesterday"

# Recall memories
curl "http://localhost:4567/api/recall?topic=database&strategy=hybrid&limit=5"
curl "http://localhost:4567/api/recall?topic=billing&timeframe=last%20week"
curl "http://localhost:4567/api/recall?topic=billing&timeframe=today&time_axis=recorded"

# Get stats
curl http://localhost:4567/api/stats

# Tag tree
curl http://localhost:4567/api/tags
```

## See Also

- [Getting Started Guide](../guides/getting-started.md)
- [MCP Server Guide](https://madbomber.github.io/htm-cli/mcp/server/)
- [Configuration Guide](../guides/configuration.md)
