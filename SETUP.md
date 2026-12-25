# HTM Setup Guide

## Prerequisites

1. **Ruby** (version 4.0 or higher)
2. **PostgreSQL** (17 recommended, with pgvector and pg_trgm extensions)
3. **LM Studio** (for embeddings and tag extraction via RubyLLM)

## PostgreSQL Setup

### 1. Install PostgreSQL

**macOS (via Homebrew):**
```bash
brew install postgresql@17
brew services start postgresql@17
```

**Ubuntu/Debian:**
```bash
sudo apt install postgresql postgresql-contrib
sudo systemctl start postgresql
```

### 2. Install pgvector Extension

**macOS:**
```bash
brew install pgvector
```

**Ubuntu/Debian:**
```bash
sudo apt install postgresql-17-pgvector
```

**From source:**
```bash
git clone https://github.com/pgvector/pgvector.git
cd pgvector
make
sudo make install
```

### 3. Create Database and Enable Extensions

The `htm` command comes from the [htm-cli](https://github.com/MadBomber/htm-cli) gem (`gem install htm-cli`); in a checkout of this repository it is a development dependency, run as `bundle exec htm`.

`htm db create` creates the database named by your configuration and enables both extensions. To do it by hand:

```bash
# Create the development database (the name must be {service_name}_{environment})
createdb htm_development

# Enable required extensions
psql htm_development -c "CREATE EXTENSION IF NOT EXISTS vector;"
psql htm_development -c "CREATE EXTENSION IF NOT EXISTS pg_trgm;"

# Verify extensions
psql htm_development -c "SELECT extname, extversion FROM pg_extension;"
```

### 4. Set Environment Variable

```bash
# Add to your ~/.bashrc or ~/.zshrc
export HTM_DATABASE__URL="postgresql://postgres@localhost:5432/htm_development"

# Or for a specific user with password
export HTM_DATABASE__URL="postgresql://username:password@localhost:5432/htm_development"
```

### 5. Verify Connection

```bash
htm db verify          # or, in a checkout: bundle exec htm db verify
```

You should see the host, port, database and user, then:
```
  ✓ pgvector version: 0.8.x
✓ Connection successful!
```

## LM Studio Setup

HTM uses RubyLLM with the LM Studio provider (`:lms`, from the `ruby_llm-providers-lms` gem, installed and loaded automatically with HTM) for embeddings, tag extraction and proposition extraction. You need to install and run LM Studio locally.

### 1. Install LM Studio

Download LM Studio from https://lmstudio.ai. It ships the `lms` command-line tool; if `lms` is not on your PATH after installing, run LM Studio once and follow its prompt to install the CLI.

### 2. Start the LM Studio Server

```bash
lms server start

# Verify it's running (OpenAI-compatible API):
curl http://localhost:1234/v1/models
```

### 3. Download Required Models

```bash
# Embedding model (768 dimensions)
lms get nomic-embed-text-v1.5

# Chat model (for tag and proposition extraction)
lms get google/gemma-3-4b

# Verify models are available
lms ls
```

Load the models before running HTM with a concurrent job backend (`ruby examples/00_lms_setup.rb` does it, or `lms load <model>`): LM Studio's "Only Keep Last JIT Loaded Model" setting (Developer > Server Settings, on by default) keeps one on-demand model at a time, so the embedding and tag jobs unload each other's model ("Model is unloaded"). Models loaded with `lms load` stay loaded.

### 4. Test Embedding Generation

```bash
# Test that embeddings work
curl http://localhost:1234/v1/embeddings \
  -H "Content-Type: application/json" \
  -d '{
  "model": "text-embedding-nomic-embed-text-v1.5",
  "input": "Hello, world!"
}'
```

### Optional: Custom LM Studio URL

If LM Studio is running on a different host/port, set the environment variable:

```bash
export HTM_PROVIDERS__LMS__URL="http://custom-host:1234/v1"
```

## Environment Variables Reference

| Variable | Description | Example Value |
|----------|-------------|---------------|
| `HTM_DATABASE__URL` | Full PostgreSQL connection URL (preferred) | `postgresql://postgres@localhost:5432/htm_development` |
| `HTM_DATABASE__NAME` | Database name (fallback) | `htm_development` |
| `HTM_DATABASE__USER` | Database user (fallback) | `postgres` |
| `HTM_DATABASE__PASSWORD` | Database password (fallback) | `` |
| `HTM_DATABASE__HOST` | Database host (fallback) | `localhost` |
| `HTM_DATABASE__PORT` | Database port (fallback) | `5432` |
| `HTM_DATABASE__POOL_SIZE` | Connections in the process-wide pool | `10` |
| `HTM_DATABASE__STATEMENT_TIMEOUT` | Query timeout in ms | `30000` |
| `HTM_DATABASE__HNSW_EF_SEARCH` | Candidates a vector search looks at, 1 to 1000 | `200` |
| `HTM_PROVIDERS__LMS__URL` | LM Studio server URL | `http://localhost:1234/v1` |
| `HTM_ENV` | Environment (`development`, `test`, `production`); falls back to `RAILS_ENV`, `RACK_ENV`, then `development` | `development` |

## Development Workflow

### Quick Start

```bash
# 1. Set database URL (if not in shell config)
export HTM_DATABASE__URL="postgresql://postgres@localhost:5432/htm_development"

# 2. Install dependencies
bundle install

# 3. Initialize database schema
bundle exec htm db setup

# 4. Run tests
asgard test

# 5. Try the basic example (uses its own htm_examples database)
asgard examples setup
asgard examples basic
```

### Testing

HTM uses Minitest for testing. Tests run against the `htm_test` database; `asgard test` sets the test environment.

```bash
# Create the test database (one time)
HTM_ENV=test bundle exec htm db create
HTM_ENV=test bundle exec htm db setup

# Run all tests
asgard test

# Run specific test files (other arguments pass to Minitest)
asgard test test/embedding_service_test.rb
asgard test test/integration_test.rb -n /recall/
```

## Project Structure

```
HTM/
├── lib/
│   ├── htm.rb                    # Main HTM class
│   ├── htm/
│   │   ├── database.rb           # Database setup, migrations and schema
│   │   ├── sequel_config.rb      # Sequel connection pool
│   │   ├── vector_session.rb     # pgvector settings of each connection
│   │   ├── long_term_memory.rb   # PostgreSQL-backed storage
│   │   ├── working_memory.rb     # In-memory active context
│   │   ├── embedding_service.rb  # RubyLLM embedding generation
│   │   ├── tag_service.rb        # Hierarchical tag extraction
│   │   ├── proposition_service.rb # Atomic proposition extraction
│   │   ├── config.rb             # Multi-provider LLM configuration
│   │   ├── config/defaults.yml   # Default configuration values
│   │   ├── models/               # Sequel models (Node, Tag, Robot, ...)
│   │   ├── jobs/                 # Background jobs (embeddings, tags, propositions, entities, relationships)
│   │   └── version.rb            # Version constant
├── db/
│   ├── migrate/                  # Sequel migrations
│   └── schema.sql                # Database schema
├── test/
│   ├── test_helper.rb            # Minitest configuration
│   ├── embedding_service_test.rb # Embedding tests
│   └── integration_test.rb       # Full integration tests
├── examples/
│   ├── examples_helper.rb        # Shared setup (htm_examples database)
│   └── 01_basic_usage.rb         # Basic usage example
├── SETUP.md                      # This file
├── README.md                     # Project overview
├── Gemfile
├── htm.gemspec
├── bin/console                  # IRB with the library loaded (helpers in bin/console_helpers.rb)
├── Archspec.rb                  # the designed architecture, checked by `asgard quality`
├── .loki                        # asgard tasks for developing HTM
└── test.loki, examples.loki, doc.loki, htm_cli.loki  # repo-only asgard tasks
```

## Troubleshooting

### LM Studio Issues

If you encounter embedding errors:

```bash
# Verify the LM Studio server is running
curl http://localhost:1234/v1/models

# Check if models are downloaded
lms ls

# Test embedding generation
curl http://localhost:1234/v1/embeddings -H "Content-Type: application/json" \
  -d '{"model": "text-embedding-nomic-embed-text-v1.5", "input": "Test"}'

# Stream LM Studio server logs
lms log stream
```

**Common LM Studio Errors:**

- **"connection refused"**: The LM Studio server is not running. Start it with `lms server start` or from the Developer tab in the LM Studio app.
- **"model not found"**: Run `lms get nomic-embed-text-v1.5` (or `lms get google/gemma-3-4b` for tag extraction) to download the model.
- **Custom URL not working**: Ensure `HTM_PROVIDERS__LMS__URL` is set correctly and ends in `/v1`.

### Database Connection Issues

If you get connection errors:

```bash
# Verify environment variable is set
echo $HTM_DATABASE__URL

# Test connection manually
psql $HTM_DATABASE__URL -c "SELECT 1"

# Check PostgreSQL is running
brew services list | grep postgresql  # macOS
systemctl status postgresql           # Linux
```

### Extension Issues

If extensions aren't available:

```bash
# Check if pgvector is installed
psql htm_development -c "SELECT * FROM pg_available_extensions WHERE name = 'vector';"

# Re-run extension setup
psql htm_development -c "CREATE EXTENSION IF NOT EXISTS vector; CREATE EXTENSION IF NOT EXISTS pg_trgm;"

# Check extension status
psql htm_development -c "SELECT extname, extversion FROM pg_extension ORDER BY extname"
```

### Test Database

Tests use a separate `htm_test` database (the name must follow `{service_name}_{environment}`):

```bash
HTM_ENV=test bundle exec htm db create   # creates htm_test with pgvector and pg_trgm
HTM_ENV=test bundle exec htm db setup
```

## Resources

- **LM Studio**: https://lmstudio.ai/
- **RubyLLM**: https://github.com/crmne/ruby_llm
- **pgvector Docs**: https://github.com/pgvector/pgvector
- **PostgreSQL Docs**: https://www.postgresql.org/docs/
- **Architecture decisions**: `.architecture/decisions/adrs/`

## Support

For issues or questions:
1. Check the ADRs in `.architecture/decisions/adrs/` for design decisions
2. Review examples in `examples/` directory
3. Run tests with `asgard test` (Minitest framework)
4. Check LM Studio server status (`curl http://localhost:1234/v1/models`) for embedding issues
