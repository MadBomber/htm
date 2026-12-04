# Setting Up Local PostgreSQL Database for HTM

This guide walks through setting up a local PostgreSQL database with all required extensions for HTM development.

## Prerequisites

- macOS with Homebrew installed
- PostgreSQL 14+ (PostgreSQL 17.6 recommended)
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

Update your `.envrc` file (already done):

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
createdb htm_development
```

## Step 5: Enable Extensions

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

This will:
1. Verify extensions are available
2. Create HTM schema (tables, indexes, triggers)
3. Run any pending migrations

Expected output:

```
✓ pgvector version: X.X.X
✓ pg_trgm version: X.X.X
Creating HTM schema...
✓ Schema created
✓ HTM database schema created successfully
```

## Step 7: Test with Sample Data

```bash
htm db seed
```

This will:
1. Initialize HTM with real EmbeddingService
2. Create 6 sample conversation messages
3. Generate embeddings client-side using your local LM Studio server

Expected output:

```
Seeding database with sample data...
Note: This requires LM Studio to be running locally for embedding generation.

  Creating sample conversation...
✓ Database seeded with 6 conversation messages (3 exchanges)
```

## Available Database Commands

```bash
htm db setup      # Set up database schema and run migrations
htm db migrate    # Run pending migrations
htm db status     # Show migration status
htm db drop       # Drop all HTM tables (WARNING: destructive!)
htm db reset      # Drop all tables and set up again
htm db verify     # Test database connection
htm db console    # Open PostgreSQL console
htm db seed       # Seed database with sample data
htm db info       # Show database info (size, tables, extensions)
```

`htm help` lists every command; see the [Command Line reference](guides/cli.md).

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

### Error: "Database configuration not found"

**Problem:** Environment variables not loaded.

**Solution:**
```bash
direnv allow
echo $HTM_DATABASE__URL  # Verify it's set
```

## Switching to a Remote Database

To switch to a remote PostgreSQL database (e.g. production), update your environment:

```bash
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
HTM Database Information
================================================================================

Connection:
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
  tags: X rows
  robots: X rows
  schema_migrations: X rows

Database Size: XX MB
================================================================================
```

## Next Steps

Once your local database is set up:

1. Run tests: `asgard test`
2. Start using HTM in your application
3. Embeddings will be generated client-side using LM Studio
4. Check operations_log table to see all HTM operations

## Architecture Notes

With this setup:

- **PostgreSQL** runs on your localhost
- **LM Studio** runs on your localhost at port 1234
- **HTM Ruby client** connects to both PostgreSQL and LM Studio
- **Embeddings** are generated client-side before database insertion
- **Simple, reliable architecture** that works on all platforms

This is the ideal development environment for HTM.
