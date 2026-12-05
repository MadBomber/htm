# HTM Memory Explorer

A full-stack Rails application demonstrating HTM integration with a compelling UI/UX for exploring and managing semantic memories.

## Features

- **Dashboard** - Overview of memory statistics, recent memories, top tags, and active robots
- **Memories Browser** - Full CRUD for memories with search, filtering, soft delete, and restore
- **Tag Visualization** - View tags as a list, text tree, or SVG hierarchy diagram
- **Robots Management** - Manage LLM agents in the hive mind architecture
- **Semantic Search** - Compare vector, full-text, and hybrid search strategies
- **File Loading** - Load markdown files with automatic chunking and re-sync

## Tech Stack

- Rails 8.1
- Tailwind CSS via CDN (no build step required)
- PostgreSQL with pgvector
- HTM gem for semantic memory management
- Propshaft for asset pipeline
- Auto-refresh via vanilla JavaScript (no Turbo/Hotwire)

## Prerequisites

- Ruby 3.2+ (required by Rails 8.x)
- PostgreSQL 17+ with pgvector and pg_trgm extensions
- LM Studio server running locally (`lms server start`; for embeddings, tag extraction, and the default chat provider)
- direnv (for automatic environment setup)

## Setup

### Environment Variables (via direnv)

This project uses [direnv](https://direnv.net/) to set environment variables. This app's `.envrc` loads `examples/.envrc`, which loads the repository's root `.envrc`, then sets what this app needs.

**Variables you end up with:**

| Variable | Value | Set by | Purpose |
|----------|-------|--------|---------|
| `HTM_ENV` | `examples` | this app's `.envrc` | HTM environment (the database must be `htm_examples`) |
| `HTM_DATABASE__URL` | unset | this app's `.envrc` | `config/initializers/htm.rb` connects to `htm_examples` (override with `HTM_CHATBOT_DATABASE_URL`) |
| `RAILS_ENV` | `development` | this app's `.envrc` | Rails environment |
| `HTM_EMBEDDING__PROVIDER` / `__MODEL` | `lms` / `text-embedding-nomic-embed-text-v1.5` | root `.envrc` | Embeddings (LM Studio) |
| `HTM_TAG__PROVIDER` / `__MODEL` | `lms` / `openai/gpt-oss-20b` | root `.envrc` | Tag extraction, and the default chat model |
| `HTM_PROPOSITION__ENABLED` | `true` | root `.envrc` | Proposition extraction |
| `CHAT_MODEL` | (optional) | you | Model a new chat starts with (default: the tag model) |

To verify your environment is configured:
```bash
# Should show HTM_ENV=examples and no HTM_DATABASE__URL
env | grep HTM
```

### Installation

```bash
# Allow direnv (if prompted)
direnv allow

# Install Ruby dependencies
bundle install

# Create the Rails app database and the RubyLLM chat tables (chats, messages, ruby_llm_*)
bin/rails db:prepare

# Create and setup the HTM examples database
createdb htm_examples
psql htm_examples -c "CREATE EXTENSION IF NOT EXISTS vector; CREATE EXTENSION IF NOT EXISTS pg_trgm;"

# Initialize HTM schema
HTM_ENV=examples bundle exec htm db setup

# Ensure LM Studio models are available
lms server start
lms get nomic-embed-text-v1.5
lms get openai/gpt-oss-20b   # the root .envrc's tag and chat model
```

**Note:** This app uses two databases:
- `chatbot_development` - Rails application database: the chat transcripts, persisted by RubyLLM 2.x `acts_as_chat` / `acts_as_message`
- `htm_examples` - HTM memory database (`config/initializers/htm.rb`; override with `HTM_CHATBOT_DATABASE_URL`)

## Running

```bash
# Start the Rails server
./bin/dev

# Or start manually
bundle exec rails server
```

## Screenshots

The app features a dark theme with:
- Clean dashboard with statistics cards
- Memory browser with tag filtering
- Interactive search playground comparing strategies
- Tag hierarchy visualization (text tree + SVG)
- Robot management for multi-agent scenarios

## How HTM Integration Works

1. The HTM gem includes a Rails Railtie (`lib/htm/railtie.rb`)
2. When Rails boots, the Railtie automatically:
   - Configures HTM to use `Rails.logger`
   - Sets job backend to `:active_job` (or `:inline` in test env)
   - Verifies database connection in development

   HTM's maintenance commands come from the `htm` executable (`bundle exec htm db setup`, ...), not Rake tasks.

3. The `ApplicationController` provides a `htm` helper method that creates an HTM instance scoped to the current robot (session-based)

4. All HTM features are exposed through the UI:
   - `htm.remember()` - Add memories (Memories > New), with an optional "when did it happen" (`occurred_at:`)
   - `htm.recall()` - Search memories (Search page): timeframe, which time it reads (`time_axis:` when it happened or when it was stored), and `as_of:`
   - Memory pages show when each memory happened, its time source and validity, beside when it was stored
   - `htm.forget()` / `htm.restore()` - Soft delete/restore
   - `htm.load_file()` - Load markdown files (Files page)
   - Tag hierarchy visualization via `HTM::Models::Tag.tree_svg`

## Pages

| Route | Description |
|-------|-------------|
| `/` | Dashboard with stats and overview |
| `/memories` | Browse, search, and filter memories |
| `/memories/new` | Add a new memory |
| `/memories/deleted` | View and restore deleted memories |
| `/tags` | Browse tags (list, tree, or diagram view) |
| `/robots` | Manage robots and switch active robot |
| `/search` | Semantic search playground |
| `/files` | File loading and management |

## Development

The app uses:
- `propshaft` for asset pipeline (CSS/images only)
- Tailwind CSS via CDN (no build step)
- Vanilla JavaScript for auto-refresh (no Turbo/Hotwire)
- Manual offset/limit pagination (no Kaminari)

No JavaScript build step required. Frontend dependencies loaded via CDN.

## Maintenance

**Uploaded Files:** Files uploaded via the web UI are stored in `tmp/uploads/`. These files are kept to support the "Sync" feature which re-reads files from disk. To clean up old uploads:

```bash
# Remove all uploaded files (will break sync for uploaded files)
rm -rf tmp/uploads/*
```
