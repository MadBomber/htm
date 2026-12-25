# Development Setup Guide

This guide will walk you through setting up a complete HTM development environment from scratch.

## Overview

Setting up HTM for development involves:

1. Cloning the repository
2. Installing Ruby and system dependencies
3. Installing Ruby gem dependencies
4. Setting up PostgreSQL database
5. Configuring an LLM provider (LM Studio, OpenAI, etc.)
6. Verifying your setup
7. Running tests and examples

Let's get started!

## Prerequisites

Before you begin, ensure you have:

- **macOS, Linux, or WSL2** (Windows Subsystem for Linux)
- **Git** installed (`git --version`)
- **Ruby 4.0 or higher** (we'll install this; the repository pins `4.1.0-preview1` in `.ruby-version`)
- **Internet connection** (for downloading dependencies)

## Step 1: Clone the Repository

### Fork the Repository (Recommended for Contributors)

If you plan to submit pull requests, fork the repository first:

1. Visit [https://github.com/madbomber/htm](https://github.com/madbomber/htm)
2. Click the "Fork" button in the upper right
3. Clone your fork:

```bash
git clone https://github.com/YOUR_USERNAME/htm.git
cd htm
```

### Or Clone Directly (For Read-Only Access)

```bash
git clone https://github.com/madbomber/htm.git
cd htm
```

### Clone the Shared Development Tasks

HTM's `.loki` imports the shared build, install, release, quality-gate and documentation tasks with `import_up "repo_dev.loki"`: a file in a directory above the checkout that imports them from the [`dev`](https://github.com/MadBomber/dev) repository, so htm and htm-cli share one list. Clone `dev` beside `htm` and create that file:

```bash
cd ..
git clone https://github.com/MadBomber/dev.git
cat > repo_dev.loki <<'LOKI'
import_up "dev/quality.loki"
import_up "dev/git.loki"
import_up "dev/iterm_tasks.loki"
import_up "dev/doc_tasks.loki"
import_up "dev/gem_tasks.loki"
LOKI
cd htm
```

Without it, only HTM's own tasks (`test`, `examples`, the `doc` additions) are available.

### Add Upstream Remote (For Forked Repos)

If you forked, add the original repository as upstream:

```bash
git remote add upstream https://github.com/madbomber/htm.git
git fetch upstream
```

## Step 2: Install Ruby

HTM requires Ruby 4.0 or higher (`required_ruby_version >= 4.0`); the repository's `.ruby-version` pins `4.1.0-preview1`. We recommend using **rbenv** for managing Ruby versions.

### Check Current Ruby Version

```bash
ruby --version
# Example output: ruby 4.1.0preview1 ... [arm64-darwin25]
```

If you already have the version in `.ruby-version`, you can skip to Step 3.

### Install rbenv (macOS)

```bash
# Install rbenv and ruby-build
brew install rbenv ruby-build

# Initialize rbenv in your shell
echo 'eval "$(rbenv init - bash)"' >> ~/.bashrc
source ~/.bashrc

# Verify installation
rbenv --version
```

### Install rbenv (Linux)

```bash
# Clone rbenv
git clone https://github.com/rbenv/rbenv.git ~/.rbenv

# Add to PATH
echo 'export PATH="$HOME/.rbenv/bin:$PATH"' >> ~/.bashrc
echo 'eval "$(rbenv init - bash)"' >> ~/.bashrc
source ~/.bashrc

# Install ruby-build
git clone https://github.com/rbenv/ruby-build.git "$(rbenv root)"/plugins/ruby-build
```

### Install the Repository's Ruby

```bash
# From the htm directory: installs the version named in .ruby-version
rbenv install

# Verify installation (rbenv selects it from .ruby-version)
ruby --version
# Should show: ruby 4.1.0preview1
```

If `rbenv install` does not know the version, update ruby-build (`brew upgrade ruby-build`, or `git -C "$(rbenv root)"/plugins/ruby-build pull`).

## Step 3: Install Ruby Dependencies

HTM uses Bundler to manage Ruby gem dependencies.

### Install Bundler

```bash
gem install bundler

# Verify installation
bundle --version
```

### Install Project Dependencies

```bash
# From the htm directory
bundle install
```

This will install, among others:

- **pg**, **sequel**, **sequel_pg**: PostgreSQL adapter and the Sequel ORM
- **ruby_llm** (2.x) and the **ruby_llm-providers-*** gems (`lms`, `apfel`, `claude_code`, `codex`, `copilot`): LLM clients for embeddings, tags and propositions
- **robot_lab**: the background memory teams
- **tiktoken_ruby**: Token counting for working memory
- **thor**: the `htm` command line
- **async**: background job execution
- **asgard**: Task runner for the `.loki` task files
- **minitest**, **parallel_tests**, **simplecov**: Testing, parallel runs and coverage
- **rubocop**, **flog**, **yard**, **pgdd**: Quality gates and documentation
- **debug_me**: Debugging utility

### Verify Installation

```bash
bundle exec ruby -e "require 'htm'; puts HTM::VERSION"
# Prints the installed version, such as 0.3.0
```

## Step 4: Set Up PostgreSQL Database

HTM requires PostgreSQL 17 with the pgvector and pg_trgm extensions. The first migration enables both, so `htm db setup` fails if pgvector is not installed on the server; pg_trgm ships with PostgreSQL. You have two options:

### Option A: Local PostgreSQL (macOS/Homebrew)

```bash
# Install PostgreSQL 17 and pgvector
brew install postgresql@17 pgvector
brew services start postgresql@17

# Point HTM at the development database
export HTM_DATABASE__URL="postgresql://$(whoami)@localhost:5432/htm_development"

# Create the database and enable pgvector and pg_trgm
bundle exec htm db create
```

### Option B: Local PostgreSQL with Docker

For Docker-based development, use the pgvector image:

```bash
# Create docker-compose.yml
cat > docker-compose.yml <<'EOF'
services:
  postgres:
    image: pgvector/pgvector:pg17
    environment:
      POSTGRES_USER: htm
      POSTGRES_PASSWORD: devpassword
      POSTGRES_DB: htm_development
    ports:
      - "5432:5432"
    volumes:
      - pg_data:/var/lib/postgresql/data

volumes:
  pg_data:
EOF

# Start PostgreSQL
docker compose up -d

# Configure environment variables
export HTM_DATABASE__URL="postgresql://htm:devpassword@localhost:5432/htm_development"
```

### Verify Database Connection

Test your database connection:

```bash
# From the htm directory
bundle exec htm db verify
```

Expected output (your values will differ):

```
Verifying HTM database connection (development)...
  Host: localhost
  Port: 5432
  Database: htm_development
  User: you
  ✓ pgvector version: 0.8.1
✓ Connection successful!
```

### Enable Required Extensions

`htm db create` enables pgvector and pg_trgm when it creates the database, and `htm db setup` runs the migration that enables both again if needed.

## Step 5: Configure LLM Provider

HTM uses RubyLLM to generate vector embeddings and extract tags. RubyLLM supports multiple providers, so you can choose what works best for your development environment.

### Supported Providers

| Provider | Best For | Setup Required |
|----------|----------|----------------|
| **LM Studio** (`:lms`, default) | Local development, privacy | Install LM Studio + models |
| **OpenAI** | Production, high-quality | API key only |
| **Anthropic** | Claude models for tags | API key only |
| **Gemini** | Google Cloud users | API key only |
| **apfel**, **Claude Code**, **Codex**, **Copilot** | Chat-only: tags and propositions, not embeddings | Local tool / CLI login |

Azure, Bedrock, DeepSeek, HuggingFace and OpenRouter are also supported. The `:lms`, `:apfel`, `:claude_code`, `:codex` and `:copilot` providers come from the `ruby_llm-providers-*` gems, which HTM depends on and loads automatically.

### Option A: LM Studio (Recommended for Development)

LM Studio runs models locally with no API costs and serves an OpenAI-compatible API at `http://localhost:1234/v1`.

#### Install LM Studio

Download LM Studio for macOS, Linux or Windows from [https://lmstudio.ai](https://lmstudio.ai). It ships the `lms` CLI; if `lms` is not on your PATH, run LM Studio once and follow its prompt to install the CLI.

#### Start the LM Studio Server

```bash
lms server start
```

Verify it's running:

```bash
curl http://localhost:1234/v1/models
```

#### Download Required Models

```bash
# Download embedding model (768 dimensions)
lms get nomic-embed-text-v1.5

# Download tag and proposition extraction model
lms get google/gemma-3-4b

# Verify models
lms ls
```

HTM's defaults refer to these as `text-embedding-nomic-embed-text-v1.5` and `google/gemma-3-4b`. Load the models before running HTM with a concurrent job backend (`ruby examples/00_lms_setup.rb` does it, or `lms load <model>`): LM Studio's "Only Keep Last JIT Loaded Model" setting (Developer > Server Settings, on by default) keeps one on-demand model at a time, so the embedding and tag jobs unload each other's model ("Model is unloaded"). Models loaded with `lms load` stay loaded.

#### Configure Custom URL (Optional)

```bash
export HTM_PROVIDERS__LMS__URL="http://custom-host:1234/v1"
```

### Option B: Gemini (cloud)

OpenAI's embedding models have more than 1,000 dimensions, which the `sparsevec` index rejects, so use a cloud model of 1,000 dimensions or fewer such as Gemini's 768-dimension `text-embedding-004`:

```bash
export HTM_PROVIDERS__GEMINI__API_KEY="..."
```

Configure in your code:
```ruby
HTM.configure do |config|
  config.embedding.provider = :gemini
  config.embedding.model = 'text-embedding-004'
end
```

### Option C: Other Providers

Set the appropriate API key:
```bash
export HTM_PROVIDERS__ANTHROPIC__API_KEY="sk-ant-..."
export HTM_PROVIDERS__GEMINI__API_KEY="..."
```

## Step 6: Initialize Database Schema

Now that everything is set up, initialize the HTM database schema:

```bash
# Run database setup
bundle exec htm db setup
```

This runs every migration in `db/migrate/`, creating the tables, indexes, check constraints and the `nodes_event_time` trigger. `htm db status` shows which migrations have run. See the [Schema Documentation](schema.md) for details.

### Alternative: Manual Setup

You can also load the schema dump or call the setup method directly:

```bash
# Load db/schema.sql
bundle exec htm db schema_load

# Or using Ruby
bundle exec ruby -r ./lib/htm -e "HTM::Database.setup"
```

## Step 7: Verify Your Setup

Let's make sure everything is working correctly.

### Run the Test Suite

The tests use their own database, `htm_test`. Create it once:

```bash
HTM_ENV=test bundle exec htm db create
HTM_ENV=test bundle exec htm db setup
```

Then run the suite (`asgard test` always points it at `htm_test`):

```bash
asgard test
```

Minitest ends with its summary line, `N runs, N assertions, 0 failures, 0 errors, N skips`. The tests mock every LLM call, so LM Studio need not be running. See the [Testing Guide](testing.md).

### Run the Example

The examples use their own database, `htm_examples`:

```bash
# Create htm_examples and set up its schema (once)
asgard examples setup

# Run examples/01_basic_usage.rb
asgard examples basic
```

The examples use the configured LLM provider (LM Studio by default) for embeddings and tags. Expected output begins:

```
HTM Basic Usage Example
...
1. Configuring HTM...
✓ HTM configured (inline job backend)

2. Initializing HTM for 'Code Helper' robot...
✓ HTM initialized
  Robot ID: 1
  Robot Name: Code Helper
  Embedding Service: lms (text-embedding-nomic-embed-text-v1.5)

3. Remembering information...
✓ Remembered decision about database choice (node 1)
...
```

## Development Tools

HTM's development tasks are [asgard](https://github.com/MadBomber/asgard) tasks in `.loki` files (`gem install asgard`). The repository's `.loki` imports the repo-only `test.loki`, `examples.loki` and `doc.loki`, and the shared tasks from the sibling `dev` repository. HTM's operational commands (`db`, `enrich`, `files`, `robots`, `tags`) are subcommands of the `htm` executable; from a checkout run them as `bundle exec htm ...` (see the [Command Line reference](https://madbomber.github.io/htm-cli/)):

### Available Asgard Tasks

```bash
# Show all available tasks
asgard help

# Highlights:
# asgard doc SUBCOMMAND       # YARD, database and MkDocs documentation
# asgard examples SUBCOMMAND  # run the examples against htm_examples
# asgard quality              # every *_check quality gate, in parallel
# asgard stats                # library and test line counts
# asgard test [ARGS]          # run the test suite against htm_test
# asgard test_check           # the suite in parallel, one database per worker
```

### Common Development Commands

```bash
# Run all tests
asgard test

# Test database connection
bundle exec htm db verify

# Run the basic example
asgard examples basic

# Run the quality gates
asgard quality

# Show code statistics
asgard stats

# Setup database schema
bundle exec htm db setup

# Show every htm command
bundle exec htm help
```

## Environment Configuration

HTM uses environment variables for configuration. Here's a complete reference:

### Database Variables

| Variable | Description | Example |
|----------|-------------|---------|
| `HTM_DATABASE__URL` | Full PostgreSQL connection URL (preferred) | `postgresql://user:pass@localhost:5432/htm_development` |
| `HTM_DATABASE__NAME` | Database name | `htm_development` |
| `HTM_DATABASE__USER` | Database username | `postgres` |
| `HTM_DATABASE__PASSWORD` | Database password | `your_password` |
| `HTM_DATABASE__HOST` | Database host | `localhost` |
| `HTM_DATABASE__PORT` | Database port | `5432` |
| `HTM_DATABASE__POOL_SIZE` | Connections in the process-wide pool | `10` |
| `HTM_DATABASE__STATEMENT_TIMEOUT` | Query timeout in ms | `30000` |
| `HTM_DATABASE__HNSW_EF_SEARCH` | Candidates a vector search looks at, 1 to 1000 | `200` |
| `HTM_SERVICE__NAME` | Service identifier (for DB naming) | `htm` |
| `HTM_ENV` | Environment (`development`, `test`, `production`, ...); the database must be named `{service}_{environment}` | `development` |

### LLM Provider Variables

| Variable | Description | Example |
|----------|-------------|---------|
| `HTM_PROVIDERS__LMS__URL` | LM Studio server URL (if using LM Studio) | `http://localhost:1234/v1` |
| `HTM_PROVIDERS__OPENAI__API_KEY` | OpenAI API key (if using OpenAI) | `sk-...` |
| `HTM_PROVIDERS__ANTHROPIC__API_KEY` | Anthropic API key (if using Anthropic) | `sk-ant-...` |
| `HTM_PROVIDERS__GEMINI__API_KEY` | Gemini API key (if using Gemini) | `...` |

### Configuration Files

Besides environment variables, HTM reads `~/.config/htm/htm.yml` and `./config/htm.yml` over its bundled defaults; every `htm` command also takes `-c/--config PATH`. `bundle exec htm config` prints the defaults and `bundle exec htm env` lists the environment variables. See the [Configuration guide](../guides/configuration.md).

## Troubleshooting

### Common Setup Issues

#### "Cannot connect to database"

**Symptoms**: Connection refused or timeout errors

**Solutions**:

```bash
# Verify environment variables are set
echo $HTM_DATABASE__URL

# Test connection directly with psql
psql $HTM_DATABASE__URL

# For Docker, check if container is running
docker ps | grep postgres
```

#### "LLM provider connection failed"

**Symptoms**: Embedding generation fails

**Solutions for LM Studio**:

```bash
# Verify the LM Studio server is running
curl http://localhost:1234/v1/models

# Start the server
lms server start

# Check if models are downloaded
lms ls | grep nomic-embed-text

# Download models if missing
lms get nomic-embed-text-v1.5
lms get google/gemma-3-4b
```

**Solutions for Cloud Providers**:

```bash
# Verify the key HTM reads is set (plain OPENAI_API_KEY is not read)
echo $HTM_PROVIDERS__OPENAI__API_KEY
echo $HTM_PROVIDERS__ANTHROPIC__API_KEY

# Test API connectivity
curl https://api.openai.com/v1/models -H "Authorization: Bearer $HTM_PROVIDERS__OPENAI__API_KEY"
```

#### "Extension not available"

**Symptoms**: Errors about missing pgvector or pg_trgm

**Solutions**:

```bash
# Check extension status
psql $HTM_DATABASE__URL -c "SELECT extname, extversion FROM pg_extension ORDER BY extname"

# Enable them (pgvector must already be installed on the server)
psql $HTM_DATABASE__URL -c "CREATE EXTENSION IF NOT EXISTS vector;"
psql $HTM_DATABASE__URL -c "CREATE EXTENSION IF NOT EXISTS pg_trgm;"
```

#### "Bundle install fails"

**Symptoms**: Gem installation errors

**Solutions**:

```bash
# Ensure you have development tools
# macOS:
xcode-select --install

# Linux (Ubuntu/Debian):
sudo apt-get install build-essential libpq-dev

# Update RubyGems and Bundler
gem update --system
gem install bundler

# Clear bundle cache and retry
bundle clean --force
bundle install
```

#### "Test failures"

**Symptoms**: Tests fail with database or connection errors

**Solutions**:

```bash
# Ensure the test database exists and is migrated
HTM_ENV=test bundle exec htm db create
HTM_ENV=test bundle exec htm db migrate

# Verify the test database connection
HTM_ENV=test bundle exec htm db verify

# Run tests with verbose output
asgard test_verbose
```

If `asgard test_check` fails on a worker database, run `asgard test_dbs` to create or migrate `htm2_test`, `htm3_test`, ...

```bash
asgard test_dbs
```

### SSL/TLS Issues

If you see SSL certificate errors:

```bash
# HTM's default sslmode is prefer (require in production); a URL can set it
echo $HTM_DATABASE__URL | grep sslmode

# For local development
export HTM_DATABASE__URL="postgresql://user:pass@localhost:5432/htm_development"
```

### Ruby Version Issues

If you see Ruby version errors:

```bash
# Check Ruby version
ruby --version

# Install the version in .ruby-version
rbenv install

# Reinstall gems
bundle install
```

## Development Best Practices

### Keep Your Fork Updated

If you forked the repository, regularly sync with upstream:

```bash
# Fetch upstream changes
git fetch upstream

# Merge into your main branch
git checkout main
git merge upstream/main

# Push to your fork
git push origin main
```

### Use Feature Branches

Always create a branch for your changes:

```bash
# Create and switch to feature branch
git checkout -b feature/my-new-feature

# Make changes, commit, push
git add .
git commit -m "Add my new feature"
git push origin feature/my-new-feature
```

### Run Tests Before Committing

Always run the test suite before committing:

```bash
# Run all tests
asgard test

# If tests pass, commit
git commit -m "Your commit message"
```

### Use debug_me for Debugging

HTM uses the `debug_me` gem for debugging. Don't use `puts` statements:

```ruby
require 'debug_me'

def some_method(param)
  debug_me { [ :param ] }  # Outputs: param = "value"

  # For simple strings
  debug_me "Reached this point in execution"

  # Your code here
end
```

## Next Steps

Now that your development environment is set up:

1. **[Learn about Testing](testing.md)**: Understand HTM's test suite and write your own tests
2. **[Read Contributing Guide](contributing.md)**: Learn our workflow and submit your first PR
3. **[Explore the Schema](schema.md)**: Understand the database architecture
4. **[Check the Roadmap](../architecture/index.md)**: See what features are planned

## Getting Help

If you encounter issues not covered here:

- **Check existing issues**: [GitHub Issues](https://github.com/madbomber/htm/issues)
- **Ask in discussions**: [GitHub Discussions](https://github.com/madbomber/htm/discussions)
- **Review design decisions**: See the ADRs in `.architecture/decisions/adrs/`

Happy developing! We look forward to your contributions.
