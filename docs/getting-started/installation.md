# Installation Guide

This guide will walk you through setting up HTM and all its dependencies.

## Prerequisites

Before installing HTM, ensure you have:

- **Ruby 4.0 or higher** - HTM requires modern Ruby features
- **PostgreSQL 17+** - For the database backend, with the pgvector and pg_trgm extensions
- **LLM Provider** - For generating embeddings and tags (LM Studio is the default for local development, but OpenAI, Anthropic, Gemini, and others are also supported via RubyLLM)

### Check Your Ruby Version

```bash
ruby --version
# Should show: ruby 4.0.0 or higher
```

If you need to install or upgrade Ruby, we recommend using [rbenv](https://github.com/rbenv/rbenv):

```bash
# Install rbenv (macOS)
brew install rbenv ruby-build

# Install Ruby 4.0
rbenv install 4.0.0
rbenv global 4.0.0
```

## Step 1: Install the HTM Gem

### Option A: Install via Bundler (Recommended)

Add HTM to your application's `Gemfile`:

```ruby
# Gemfile
source 'https://rubygems.org'

gem 'htm'
```

Then install:

```bash
bundle install
```

### Option B: Install Directly

Install HTM directly via RubyGems:

```bash
gem install htm
```

## Step 2: Database Setup

HTM requires PostgreSQL 17+ with the pgvector extension.

### Option A: Local PostgreSQL Installation

#### macOS (using Homebrew)

```bash
# Install PostgreSQL
brew install postgresql@17

# Start PostgreSQL service
brew services start postgresql@17
```

#### Linux (Ubuntu/Debian)

```bash
# Add PostgreSQL repository
sudo sh -c 'echo "deb http://apt.postgresql.org/pub/repos/apt $(lsb_release -cs)-pgdg main" > /etc/apt/sources.list.d/pgdg.list'
wget --quiet -O - https://www.postgresql.org/media/keys/ACCC4CF8.asc | sudo apt-key add -

# Install PostgreSQL
sudo apt-get update
sudo apt-get install postgresql-17 postgresql-client-17

# Start PostgreSQL service
sudo systemctl start postgresql
sudo systemctl enable postgresql
```

### Create Database

The database name must follow HTM's naming convention, `{service_name}_{environment}` (for example `htm_development`, `htm_test`, `htm_production`); HTM refuses to use a database with any other name. The environment comes from `HTM_ENV`, then `RAILS_ENV`, then `RACK_ENV`, and defaults to `development`.

`htm db create` (Step 5, from the `htm-cli` gem) creates the database and enables the extensions for you. To do it by hand:

```bash
createdb htm_development
psql htm_development

# In psql console:
CREATE EXTENSION IF NOT EXISTS vector;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
```

### Configure Environment Variables

```bash
# Add to ~/.bashrc or your preferred config file
export HTM_DATABASE__URL="postgres://username:password@localhost:5432/htm_development"

# Or, instead of a URL, the individual parts:
# export HTM_DATABASE__NAME="htm_development"
# export HTM_DATABASE__USER="your_username"
# export HTM_DATABASE__PASSWORD="your_password"
# export HTM_DATABASE__PORT="5432"
# export HTM_DATABASE__HOST="localhost"

# Load the configuration
source ~/.bashrc
```

!!! tip "Environment Configuration"
    HTM automatically uses the `HTM_DATABASE__URL` environment variable if available. You can also set `database.url` in a config file (`./config/htm.yml` or `~/.config/htm/htm.yml`) or in an `HTM.configure` block.

## Step 3: Enable PostgreSQL Extensions

HTM requires two PostgreSQL extensions:

- **pgvector** (extension name `vector`): Vector similarity search
- **pg_trgm**: Trigram fuzzy matching for text and tag search

### Verify Extensions

List the extensions enabled in your database:

```bash
psql $HTM_DATABASE__URL -c "SELECT extname, extversion FROM pg_extension ORDER BY extname"
```

Expected output includes:

```
 extname | extversion
---------+------------
 pg_trgm | 1.6
 vector  | 0.8.1
```

Once the `htm-cli` gem is installed, `htm db verify` also checks the connection and reports the pgvector version.

!!! warning "Missing Extensions"
    If extensions are missing, you may need to install them. On Debian/Ubuntu: `sudo apt-get install postgresql-17-pgvector`. On macOS: `brew install pgvector`.

## Step 4: Configure LLM Provider

HTM uses RubyLLM to generate vector embeddings and extract tags. RubyLLM supports multiple providers, allowing you to choose what works best for your use case.

### Supported Providers

| Provider | Best For | API Key Required |
|----------|----------|------------------|
| **LM Studio** (`:lms`, default) | Local development, privacy, no API costs | No |
| **OpenAI** | Tag and proposition extraction (its embedding models exceed HTM's 1,000-dimension limit) | Yes (`HTM_PROVIDERS__OPENAI__API_KEY`) |
| **Anthropic** | Tag extraction with Claude models | Yes (`HTM_PROVIDERS__ANTHROPIC__API_KEY`) |
| **Gemini** | Google Cloud integration | Yes (`HTM_PROVIDERS__GEMINI__API_KEY`) |
| **Azure** | Enterprise Azure deployments | Yes (`HTM_PROVIDERS__AZURE__API_KEY`, `HTM_PROVIDERS__AZURE__ENDPOINT`) |
| **Bedrock** | AWS integration | Yes (`HTM_PROVIDERS__BEDROCK__ACCESS_KEY`, `HTM_PROVIDERS__BEDROCK__SECRET_KEY`) |
| **DeepSeek** | Cost-effective alternative | Yes (`HTM_PROVIDERS__DEEPSEEK__API_KEY`) |
| **HuggingFace**, **OpenRouter** | Hosted model catalogs | Yes |
| **apfel** (`:apfel`) | Apple on-device Foundation Models; chat only (tags, propositions) | No |
| **Claude Code**, **Codex**, **Copilot** (`:claude_code`, `:codex`, `:copilot`) | Chat-only providers backed by those CLIs; tags and propositions, not embeddings | Uses the CLI's own login |

The `:lms`, `:apfel`, `:claude_code`, `:codex` and `:copilot` providers come from the `ruby_llm-providers-*` gems. They are runtime dependencies of HTM and are loaded automatically, so no extra `require` is needed.

### Option A: LM Studio (Recommended for Local Development)

LM Studio runs models locally with no API costs and keeps your data private. It serves an OpenAI-compatible API on `http://localhost:1234/v1`.

#### Install LM Studio

Download LM Studio for macOS, Linux or Windows from [https://lmstudio.ai](https://lmstudio.ai). It ships the `lms` command-line tool; if `lms` is not on your PATH after installing, run LM Studio once and follow its prompt to install the CLI.

#### Start the LM Studio Server

```bash
lms server start

# Verify it's running:
curl http://localhost:1234/v1/models
```

#### Download Required Models

```bash
# Download embedding model (768 dimensions)
lms get nomic-embed-text-v1.5

# Download tag and proposition extraction model
lms get google/gemma-3-4b

# Verify models are available
lms ls
```

HTM refers to these models as `text-embedding-nomic-embed-text-v1.5` and `google/gemma-3-4b` (LM Studio model ids have no `:latest` suffix). Load the models before running HTM with a concurrent job backend (`ruby examples/00_lms_setup.rb` does it, or `lms load <model>`): LM Studio's "Only Keep Last JIT Loaded Model" setting (Developer > Server Settings, on by default) keeps one on-demand model at a time, so the embedding and tag jobs unload each other's model ("Model is unloaded"). Models loaded with `lms load` stay loaded.

#### Configure Environment (Optional)

If LM Studio is running on a different host or port:

```bash
export HTM_PROVIDERS__LMS__URL="http://custom-host:1234/v1"
```

### Option B: OpenAI

OpenAI works well for tag and proposition extraction. Its embedding models (`text-embedding-3-small` is 1536-dimensional) are rejected: embeddings are stored as `sparsevec(2000)` and the HNSW index allows at most 1,000 non-zero values, so keep a model of 1,000 dimensions or fewer (LM Studio's nomic model, Gemini's `text-embedding-004`) for embeddings.

```bash
# Set your API key
export HTM_PROVIDERS__OPENAI__API_KEY="sk-..."
```

Configure HTM to use OpenAI for tags:

```ruby
HTM.configure do |config|
  config.tag.provider = :openai
  config.tag.model = 'gpt-4o-mini'
end
```

### Option C: Other Providers

For Anthropic, Gemini, Azure, Bedrock, or DeepSeek, set the appropriate API key and configure HTM:

```bash
# Example: Anthropic
export HTM_PROVIDERS__ANTHROPIC__API_KEY="sk-ant-..."

# Example: Gemini
export HTM_PROVIDERS__GEMINI__API_KEY="..."
```

```ruby
HTM.configure do |config|
  config.tag.provider = :anthropic
  config.tag.model = 'claude-3-haiku-20240307'
end
```

!!! tip "Mix and Match Providers"
    You can use different providers for embeddings and tags. For example, use LM Studio for local embedding generation and OpenAI for tag extraction.

## Step 5: Initialize HTM Database Schema

Run the database setup to create HTM's tables and schema:

### Option A: Using the htm CLI (Recommended)

```bash
# The htm command is in its own gem
gem install htm-cli

# Create the database (with pgvector and pg_trgm) if it doesn't exist
htm db create

# Initialize the database schema
htm db setup

# Verify the setup
htm db verify
```

### Option B: Using Ruby

```ruby
require 'htm'

# Run database setup
HTM::Database.setup
```

This enables the extensions and runs the Sequel migrations in `db/migrate/`, creating these tables:

- **`nodes`**: Main memory storage with `sparsevec` embeddings, event time and epistemic status
- **`tags`** and **`node_tags`**: Hierarchical categorization
- **`robots`** and **`robot_nodes`**: Robot registry and which robot remembered what
- **`node_relationships`**: Weighted edges between nodes with similar embeddings or shared entities
- **`node_links`**: History links (`supersedes`, `merged_into`, `archived_into`, `derived_from`, `refers_to`, `confirms`, `contradicts`)
- **`file_sources`**: Source file metadata for loaded documents
- **`entities`**, **`entity_aliases`** and **`node_entities`**: Named entities, their other names and which nodes mention them
- **`profile_entries`**: Entity profiles
- **`recall_logs`**: The recall log (off by default)

### htm CLI Commands

The `htm-cli` gem (`gem install htm-cli`) installs an `htm` executable that starts the MCP server and manages HTM from the command line:

| Command | Description |
|---------|-------------|
| `htm db setup` | Initialize database schema |
| `htm db verify` | Verify the connection and pgvector |
| `htm db status` | Show applied and pending migrations |
| `htm db stats` | Show record counts for all HTM tables |
| `htm env` | List the configuration environment variables |
| `htm config` | Print the default configuration (YAML) |
| `htm help` | Show every command (`db`, `enrich`, `files`, `robots`, `tags`, ...) |
| `htm mcp` | Start the MCP server |

```bash
# Check statistics after setup
htm db stats
```

Every command accepts `-c PATH` / `--config PATH` to load a YAML config file. See the [Command Line reference](https://madbomber.github.io/htm-cli/) for every command.

## Step 6: Verify Installation

Create a test script to verify everything works:

```ruby
# test_htm_setup.rb
require 'htm'

puts "Testing HTM Installation..."

# Initialize HTM
htm = HTM.new(
  robot_name: "Test Robot",
  working_memory_size: 128_000
)
# Uses configured provider, or defaults to LM Studio (:lms)

puts "✓ HTM initialized successfully"
puts "  Robot ID: #{htm.robot_id}"
puts "  Robot Name: #{htm.robot_name}"

# Add a test memory
node_id = htm.remember(
  "This is a test memory to verify HTM installation.",
  tags: ["test"]
)

puts "✓ Memory node added successfully (node ID: #{node_id})"

# Recall the memory (full-text search, no embeddings needed)
memories = htm.recall("verify HTM installation", strategy: :fulltext, limit: 5)
if memories.any?
  puts "✓ Memory recall works"
  puts "  Content: #{memories.first}"
else
  puts "✗ Failed to recall memory"
end

# Get stats
stats = htm.long_term_memory.stats
puts "✓ Memory stats:"
puts "  Total nodes: #{stats[:total_nodes]}"
puts "  Working memory: #{htm.working_memory.node_count} nodes"

# Clean up test data (permanent delete requires confirmation)
htm.forget(node_id, soft: false, confirm: :confirmed)
puts "✓ Memory deletion works"

puts "\n" + "=" * 60
puts "✓ HTM installation verified successfully!"
```

Run the test:

```bash
ruby test_htm_setup.rb
```

## Environment Variables Reference

HTM uses the following environment variables:

| Variable | Description | Default | Required |
|----------|-------------|---------|----------|
| `HTM_DATABASE__URL` | PostgreSQL connection URL | - | Yes, unless `HTM_DATABASE__NAME` is set |
| `HTM_DATABASE__NAME` | Database name (`{service_name}_{environment}`) | - | No |
| `HTM_DATABASE__USER` | Database user | - | No |
| `HTM_DATABASE__PASSWORD` | Database password | - | No |
| `HTM_DATABASE__HOST` | Database host | `localhost` | No |
| `HTM_DATABASE__PORT` | Database port | `5432` | No |
| `HTM_ENV` | Environment (then `RAILS_ENV`, `RACK_ENV`) | `development` | No |
| `HTM_PROVIDERS__LMS__URL` | LM Studio server URL (if using LM Studio) | `http://localhost:1234/v1` | No |
| `HTM_PROVIDERS__LMS__API_KEY` | LM Studio API key (only if you enabled auth) | - | No |
| `HTM_PROVIDERS__OPENAI__API_KEY` | OpenAI API key (if using OpenAI) | - | No |
| `HTM_PROVIDERS__ANTHROPIC__API_KEY` | Anthropic API key (if using Anthropic) | - | No |
| `HTM_PROVIDERS__GEMINI__API_KEY` | Gemini API key (if using Gemini) | - | No |

`htm env` lists every variable with its default.

### Example Configuration File

Create a configuration file for easy loading:

```bash
# ~/.bashrc__htm
export HTM_DATABASE__URL="postgres://user:pass@host:port/htm_production?sslmode=require"
# LM Studio (for local development; this is the default URL)
export HTM_PROVIDERS__LMS__URL="http://localhost:1234/v1"

# Or use cloud providers:
# export HTM_PROVIDERS__OPENAI__API_KEY="sk-..."
# export HTM_PROVIDERS__ANTHROPIC__API_KEY="sk-ant-..."
```

Load it in your shell:

```bash
# Add to ~/.bashrc or ~/.zshrc
source ~/.bashrc__htm
```

## Troubleshooting

### Database Connection Issues

**Error**: `PG::ConnectionBad: connection failed`

**Solutions**:

```bash
# 1. Verify HTM_DATABASE__URL is set
echo $HTM_DATABASE__URL

# 2. Test connection manually
psql $HTM_DATABASE__URL

# 3. Check if PostgreSQL is running (local installs)
pg_ctl status

# 4. Verify SSL mode for cloud databases
# Ensure URL includes: ?sslmode=require
```

### LLM Provider Connection Issues

**Error**: `Connection refused` (LM Studio) or `API key invalid` (cloud providers)

**Solutions for LM Studio**:

```bash
# 1. Check if the LM Studio server is running
curl http://localhost:1234/v1/models

# 2. Start the server
lms server start

# 3. Restart the server
lms server stop
lms server start

# 4. Verify the embedding model is downloaded
lms ls | grep nomic-embed-text
```

**Solutions for Cloud Providers**:

```bash
# Verify API key is set
echo $HTM_PROVIDERS__OPENAI__API_KEY
echo $HTM_PROVIDERS__ANTHROPIC__API_KEY

# Test API connectivity
curl https://api.openai.com/v1/models -H "Authorization: Bearer $HTM_PROVIDERS__OPENAI__API_KEY"
```

### Missing Extensions

**Error**: `PG::UndefinedFile: extension "vector" is not available`

**Solutions**:

```bash
# Install pgvector
git clone https://github.com/pgvector/pgvector.git
cd pgvector
make
sudo make install

# Enable in database
psql $HTM_DATABASE__URL -c "CREATE EXTENSION IF NOT EXISTS vector;"
```

### Ruby Version Issues

**Error**: `htm requires Ruby version >= 4.0`

**Solutions**:

```bash
# Check current version
ruby --version

# Install newer Ruby via rbenv
rbenv install 4.0.0
rbenv global 4.0.0

# Verify
ruby --version
```

### Permission Issues

**Error**: `PG::InsufficientPrivilege: permission denied`

**Solutions**:

```bash
# Ensure your database user has necessary permissions
psql $HTM_DATABASE__URL -c "
  GRANT ALL PRIVILEGES ON DATABASE your_db TO your_user;
  GRANT ALL ON ALL TABLES IN SCHEMA public TO your_user;
"
```

## Next Steps

Now that HTM is installed, you're ready to start building:

1. **[Quick Start Guide](quick-start.md)**: Build your first HTM application in 5 minutes
2. **[User Guide](../guides/getting-started.md)**: Learn all HTM features in depth
3. **[API Reference](../api/htm.md)**: Explore the complete API documentation
4. **[Examples](https://github.com/madbomber/htm/tree/main/examples)**: See real-world usage examples

## Getting Help

If you encounter issues:

1. Check the [Troubleshooting](#troubleshooting) section above
2. Review [GitHub Issues](https://github.com/madbomber/htm/issues)
3. Open a new issue with:
   - Your Ruby version (`ruby --version`)
   - Your PostgreSQL version (`psql --version`)
   - Error messages and stack traces
   - Steps to reproduce

## Additional Resources

- **RubyLLM Documentation**: [https://rubyllm.com/](https://rubyllm.com/) - Multi-provider LLM interface
- **LM Studio Documentation**: [https://lmstudio.ai/docs](https://lmstudio.ai/docs) - Local LLM provider
- **OpenAI API**: [https://platform.openai.com/docs/](https://platform.openai.com/docs/) - Cloud embeddings
- **pgvector Documentation**: [https://github.com/pgvector/pgvector](https://github.com/pgvector/pgvector)
- **PostgreSQL Documentation**: [https://www.postgresql.org/docs/](https://www.postgresql.org/docs/)
