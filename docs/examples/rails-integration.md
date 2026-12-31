# Rails Integration Example

A full-stack Rails application demonstrating HTM integration: a chatbot that draws on HTM memories (RAG), and a UI for exploring and managing them.

**Source:** [`examples/12_rails_app/`](https://github.com/madbomber/htm/tree/85ec0fc5/examples/12_rails_app) (see its [README](https://github.com/madbomber/htm/blob/85ec0fc5/examples/12_rails_app/README.md)). The app is no longer in the current tree; this page describes its last version there, commit `85ec0fc5`.

## Overview

The HTM Memory Explorer is a Rails 8.1 application with two sections.

The chatbot (`/app`):

- **Chats** - Conversations persisted by RubyLLM 2.2's `acts_as_chat` / `acts_as_message` in the Rails database
- **RAG** - Each question recalls HTM memories and puts them in the system prompt; the chat page sets the recall strategy and limit, or turns HTM context off
- **Providers and models** - Switch provider and model per chat (LM Studio by default)

The HTM management section (`/htm`):

- **Dashboard** - Overview of memory statistics, recent memories, top tags, and active robots
- **Memories Browser** - Full CRUD for memories with search, filtering, soft delete, and restore; each memory shows when it happened, its time source and validity beside when it was stored
- **Tag Visualization** - View tags as a list, a text tree with an SVG hierarchy diagram, or Mermaid
- **Robots Management** - Manage LLM agents in the hive mind architecture
- **Semantic Search** - Compare vector, full-text, and hybrid search strategies, with timeframe, time axis and `as_of`
- **File Loading** - Load markdown files with automatic chunking and re-sync

## Tech Stack

- Rails 8.1
- Tailwind CSS via CDN (no build step)
- Vanilla JavaScript for auto-refresh (no Turbo/Hotwire)
- PostgreSQL with pgvector
- RubyLLM 2.2 for chat persistence
- HTM from the repository checkout (`gem 'htm', path: '../..'`)

## Setup

The app uses two databases: `chatbot_development` (the Rails database, holding the chat transcripts) and `htm_examples` (HTM's memories).

```bash
git checkout 85ec0fc5   # the last commit with the app
cd examples/12_rails_app

# Install dependencies
bundle install

# Create the Rails app database and the RubyLLM chat tables (chats, messages, ruby_llm_*)
bin/rails db:prepare

# Create and set up the HTM examples database (or `asgard examples setup` from the repo root)
createdb htm_examples
psql htm_examples -c "CREATE EXTENSION IF NOT EXISTS vector; CREATE EXTENSION IF NOT EXISTS pg_trgm;"
HTM_ENV=examples bundle exec htm db setup

# LM Studio for embeddings, tags and chat
lms server start
lms get nomic-embed-text-v1.5
lms get google/gemma-3-4b
```

`config/initializers/htm.rb` points HTM at `htm_examples` (override with `HTM_CHATBOT_DATABASE_URL`). HTM's naming convention then requires `HTM_ENV=examples`; `examples/.envrc` sets it (with `HTM_DATABASE__URL`) when you use [direnv](https://direnv.net/), otherwise export it yourself. The chat model defaults to `CHAT_MODEL`, else `google/gemma-3-4b`.

## Running

```bash
# Start the Rails server (Procfile.dev)
./bin/dev

# Or start manually
bundle exec rails server
```

Then open http://localhost:3000 in your browser.

## Pages

| Route | Description |
|-------|-------------|
| `/` | Landing page |
| `/app` | Chats with HTM context |
| `/htm` | Dashboard with stats and overview |
| `/htm/memories` | Browse, search, and filter memories |
| `/htm/memories/new` | Add a new memory |
| `/htm/memories/deleted` | View and restore deleted memories |
| `/htm/tags` | Browse tags (list, tree, or Mermaid view) |
| `/htm/robots` | Manage robots and switch active robot |
| `/htm/search` | Semantic search playground |
| `/htm/files` | File loading and management |

## How HTM Integration Works

### Automatic Rails Integration

The HTM gem includes a Rails Railtie (`lib/htm/railtie.rb`) that automatically:

1. Configures HTM to use `Rails.logger`
2. Sets job backend to `:active_job` (or `:inline` in test env)
3. Verifies database connection in development

This app's `config/initializers/htm.rb` then sets the `:fiber` job backend and the `htm_examples` database:

```ruby
HTM.configure do |config|
  config.database.url = ENV.fetch('HTM_CHATBOT_DATABASE_URL', 'postgresql://localhost:5432/htm_examples')

  # Use fiber-based async jobs for better responsiveness
  config.job.backend = :fiber
end
```

HTM's maintenance commands (`htm db setup`, `htm db migrate`, ...) come from the `htm` executable rather than Rake tasks; run them with `bundle exec htm ...` from the application. See the [Command Line reference](https://madbomber.github.io/htm-cli/).

### Controller Helper

The `ApplicationController` provides a `htm` helper method, scoped to the robot chosen on the Robots page:

```ruby
class ApplicationController < ActionController::Base
  def htm
    @htm ||= HTM.new(robot_name: current_robot_name)
  end
  helper_method :htm

  # Allow switching robots via session
  def current_robot_name
    session[:robot_name] || 'explorer'
  end
  helper_method :current_robot_name
end
```

### Using HTM in Controllers

```ruby
class MemoriesController < ApplicationController
  def create
    # Optional: when it happened ("yesterday", "2026-03-03"). Left blank, HTM
    # reads a time from the content, else uses now.
    node_id = htm.remember(content, tags: tag_array, metadata: metadata_hash,
                                    occurred_at: params[:occurred_at].presence)
    redirect_to memory_path(node_id)
  end

  def destroy
    if params[:permanent] != 'true'
      htm.forget(@memory.id)                                    # soft delete
    else
      htm.forget(@memory.id, soft: false, confirm: :confirmed)  # permanent
    end
    redirect_to memories_path
  end

  def restore
    htm.restore(@memory.id)
    redirect_to memory_path(@memory.id)
  end
end

class SearchController < ApplicationController
  def index
    # ...
    time_options = { timeframe: timeframe_param, time_axis: @time_axis, as_of: @as_of }
    @results[@selected_strategy] = htm.recall(@query, limit: @limit, strategy: @selected_strategy,
                                              raw: true, **time_options)
  end
end
```

The memories list itself is a Sequel query (`HTM::Models::Node.eager(:tags).order(Sequel.desc(:created_at))`) filtered by tag and content, with offset/limit pagination.

### Chat with HTM Context

```ruby
class Chat < ApplicationRecord
  acts_as_chat
end

class Message < ApplicationRecord
  acts_as_message
end

# MessagesController#create: recall memories, put them in the system prompt, ask
results = htm.recall(query, strategy: settings[:strategy].to_sym, limit: settings[:limit].to_i)
@chat.with_instructions(build_system_prompt(format_context(results)), persist: false)
@chat.ask(user_content)
```

### Tag Visualization

```ruby
class TagsController < ApplicationController
  def index
    case params[:view] || 'list'
    when 'tree'
      @tree_string = HTM::Models::Tag.tree_string
      @tree_svg = HTM::Models::Tag.tree_svg(title: 'HTM Tag Hierarchy')
    when 'mermaid'
      @tree_mermaid = HTM::Models::Tag.tree_mermaid
    else
      # tags with node counts, optionally filtered by params[:prefix]
    end
  end
end
```

## Features Demonstrated

| HTM Feature | UI Component |
|-------------|--------------|
| `htm.remember()` | Memories > New form, with an optional "when did it happen" (`occurred_at:`) |
| `htm.recall()` | Search page (strategy, timeframe, `time_axis:`, `as_of:`) and the chat's context |
| `htm.forget()` | Delete button (soft or permanent) |
| `htm.restore()` | Restore button in deleted view |
| `htm.load_file()` | Files page with file browser and uploads |
| Tag hierarchy | Tags page with tree/SVG and Mermaid views |
| Robot management | Robots page with activity stats |

## Development Notes

The app uses:

- `propshaft` for the asset pipeline (CSS/images only)
- Tailwind CSS via CDN
- Vanilla JavaScript for auto-refresh
- Manual offset/limit pagination

No JavaScript build step required. Files uploaded through the Files page are kept in `tmp/uploads/` so that "Sync" can re-read them.

## See Also

- [Getting Started Guide](../guides/getting-started.md)
- [Multi-Robot Systems](../robots/multi-robot.md)
- [Search Strategies](../guides/search-strategies.md)
- [Event Time Guide](../guides/event-time.md)
