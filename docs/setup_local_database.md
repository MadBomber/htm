# Setting Up Local PostgreSQL Database for HTM

This guide walks through setting up a local PostgreSQL database with all required extensions for HTM development.

## Prerequisites

- macOS with Homebrew installed
- PostgreSQL 17 (17.6 or later recommended)
- Ruby 4.0+, the `htm` gem and the `htm-cli` gem, which provides the `htm` command (or a checkout, using `bundle exec htm`)
- LM Studio server running locally at `http://localhost:1234/v1` (`lms server start`), with `nomic-embed-text-v1.5` and `google/gemma-3-4b` downloaded (`lms get ...`)

## Why Local Database?

For local development, you'll want a PostgreSQL database on your machine for faster development and testing. HTM generates embeddings client-side using LM Studio before inserting into the database.

## Step 1: Install PostgreSQL

If you don't have PostgreSQL installed:

```bash
brew install postgresql@17
brew services start postgresql@17
```

Verify installation:

```bash
psql --version
# Should show: psql (PostgreSQL) 17.x (Homebrew)
```

## Step 2: Install Required Extensions

### 2.1 Install pgvector (Vector Similarity Search)

```bash
brew install pgvector
```

### 2.2 pg_trgm (Trigram Matching)

This extension is included with PostgreSQL, no installation needed.

## Step 3: Configure Environment

Add the settings to your `.envrc` file (read by [direnv](https://direnv.net)) or your shell profile. The database name must be `{service_name}_{environment}`, so `htm_development` for the default service and environment:

```bash
# Database connection - Localhost PostgreSQL
export HTM_DATABASE__HOST=localhost
export HTM_DATABASE__PORT=5432
export HTM_DATABASE__NAME=htm_development
export HTM_DATABASE__USER=${USER}
export HTM_DATABASE__PASSWORD=
export HTM_DATABASE__URL="postgresql://${HTM_DATABASE__USER}@${HTM_DATABASE__HOST}:${HTM_DATABASE__PORT}/${HTM_DATABASE__NAME}?sslmode=prefer"

# Client-side embedding generation
export HTM_EMBEDDING__PROVIDER=lms
export HTM_EMBEDDING__MODEL=text-embedding-nomic-embed-text-v1.5
export HTM_EMBEDDING__DIMENSIONS=768
export HTM_PROVIDERS__LMS__URL=http://localhost:1234/v1
```

Reload environment:

```bash
cd /path/to/htm
direnv allow
```

## Step 4: Create Database

```bash
htm db create     # creates htm_development and enables vector and pg_trgm
```

Or by hand:

```bash
createdb htm_development
```

## Step 5: Enable Extensions

Skip this if you used `htm db create`.

```bash
# Enable pgvector
psql -d htm_development -c "CREATE EXTENSION IF NOT EXISTS vector;"

# Enable pg_trgm (trigram matching)
psql -d htm_development -c "CREATE EXTENSION IF NOT EXISTS pg_trgm;"
```

## Step 6: Run HTM Database Setup

```bash
htm db setup
```

This runs the Sequel migrations in `db/migrate/` (the first one enables the `vector` and `pg_trgm` extensions), creating the tables, indexes and triggers.

Expected output:

```
Running Sequel migrations...
HTM: found 27 migration files
  --> Running 00001_enable_extensions...
      Completed
  ...
All migrations completed
HTM database schema created successfully
```

## Step 7: Test with Sample Data

```bash
htm db seed
```

This runs `db/seeds.rb`, which:
1. Configures HTM from the `HTM_EMBEDDING__*`, `HTM_TAG__*` and `HTM_PROVIDERS__LMS__URL` variables
2. Creates 6 sample conversation messages (3 exchanges)
3. Loads the markdown files in `db/seed_data/` (US presidents and states)
4. Generates embeddings and tags with your local LM Studio server

The output begins:

```
================================================================================
HTM Database Seeding
================================================================================

Configuration:
  Embedding Provider: lms
  ...
Creating sample conversation...
✓ Created 6 conversation messages (3 exchanges)
```

## Available Database Commands

```bash
htm db create     # Create the database with pgvector and pg_trgm
htm db setup      # Set up database schema and run migrations
htm db migrate    # Run pending migrations
htm db status     # Show migration status
htm db drop       # Drop all HTM tables (WARNING: destructive!)
htm db reset      # Drop all tables and set up again
htm db verify     # Test database connection
htm db console    # Open PostgreSQL console
htm db seed       # Seed database with sample data
htm db info       # Show database info (size, tables, extensions)
htm db stats      # Show record counts for all HTM tables
```

`htm help` lists every command; see the [Command Line reference](https://madbomber.github.io/htm-cli/).

## Troubleshooting

### Error: "type 'vector' does not exist"

**Problem:** pgvector extension not installed or not enabled.

**Solution:**
```bash
brew install pgvector
psql -d htm_development -c "CREATE EXTENSION IF NOT EXISTS vector;"
```

### Error: "pg_trgm extension not found"

**Problem:** pg_trgm not enabled (it ships with PostgreSQL but needs to be enabled).

**Solution:**
```bash
psql -d htm_development -c "CREATE EXTENSION IF NOT EXISTS pg_trgm;"
```

### Error: "Connection refused" to LM Studio

**Problem:** The LM Studio server is not running or not accessible.

**Solution:**
```bash
# Check the LM Studio server is running
curl http://localhost:1234/v1/models

# Start it if not running
lms server start
```

### Error: "No database configured for environment 'development'"

**Problem:** Environment variables not loaded (neither `HTM_DATABASE__URL` nor `HTM_DATABASE__NAME` is set).

**Solution:**
```bash
direnv allow
echo $HTM_DATABASE__URL  # Verify it's set
```

## Switching to a Remote Database

To switch to a remote PostgreSQL database (e.g. production), update your environment. The database name must match the environment, so set `HTM_ENV` too:

```bash
export HTM_ENV=production
export HTM_DATABASE__URL="postgresql://user:password@remote-host:5432/htm_production"
```

Then reload:
```bash
direnv allow
```

## Verifying Setup

Check database info:

```bash
htm db info
```

Should show:

```
HTM Database Information (development)
================================================================================

Connection:
  Environment: development
  Host: localhost
  Port: 5432
  Database: htm_development
  User: dewayne

PostgreSQL Version:
  PostgreSQL 17.6

Extensions:
  pg_trgm (X.X.X)
  plpgsql (X.X.X)
  vector (X.X.X)

HTM Tables:
  nodes: X rows
  node_tags: X rows
  node_relationships: X rows
  node_links: X rows
  tags: X rows
  robots: X rows
  robot_nodes: X rows
  file_sources: X rows
  entities: X rows
  entity_aliases: X rows
  node_entities: X rows
  recall_logs: X rows
  profile_entries: X rows
  schema_migrations: X rows

Database Size: XX MB
================================================================================
```

## Next Steps

Once your local database is set up:

1. Run tests: `asgard test`
2. Start using HTM in your application
3. Embeddings will be generated client-side using LM Studio
4. Check `htm db stats` and `htm enrich stats` to see what has been stored and enriched

## Architecture Notes

With this setup:

- **PostgreSQL** runs on your localhost
- **LM Studio** runs on your localhost at port 1234
- **HTM Ruby client** connects to both PostgreSQL and LM Studio
- **Embeddings** are generated client-side before database insertion
- **Simple, reliable architecture** that works on all platforms

This is the ideal development environment for HTM.
