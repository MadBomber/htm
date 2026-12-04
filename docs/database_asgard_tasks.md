# HTM Database Tasks Reference

Complete reference for HTM's database tasks, the `asgard db ...` group shipped in `lib/htm/loki/db.loki`. In the HTM repository they are available as soon as asgard is installed (`gem install asgard`); an application imports them as described in [Using HTM's Asgard Tasks in Your Application](using_asgard_tasks_in_your_app.md). `asgard db help` lists them.

Every task works on the database of the current environment (`HTM_ENV` > `RAILS_ENV` > `RACK_ENV` > `development`), named `<service>_<environment>`:

```bash
HTM_ENV=test asgard db create     # creates htm_test
HTM_ENV=test asgard db setup
```

## Quick Start

```bash
# First time setup
cd /path/to/htm
direnv allow                  # Load environment variables from .envrc
asgard db create           # Create the database with pgvector and pg_trgm
asgard db setup            # Create schema and run migrations
```

## Available Tasks

### Setup and Schema

#### `asgard db create`
Creates the database if it doesn't exist, then enables the pgvector and pg_trgm extensions in it.

#### `asgard db setup [--dump-schema]`
Sets up the HTM database schema and runs all migrations. With `--dump-schema`, writes `db/schema.sql` afterwards.

**What it does:**
- Verifies required extensions (pgvector, pg_trgm)
- Creates all HTM tables (nodes, tags, robots, file_sources)
- Runs all pending migrations

**When to use:** First-time setup or after dropping the database

```bash
$ asgard db setup
✓ pgvector version: 0.8.1+
✓ pg_trgm version: 1.6
Creating HTM schema...
✓ Schema created
Running migration: 001_support_variable_dimensions
  ✓ Migration 001_support_variable_dimensions applied
Running migration: 002_ontology_topic_extraction
  ✓ Migration 002_ontology_topic_extraction applied
✓ HTM database schema created successfully
```

---

### Migrations

#### `asgard db migrate`
Runs pending database migrations only.

**What it does:**
- Checks which migrations have been applied
- Runs any new migrations in `db/migrate/`
- Updates the `schema_migrations` table

**When to use:** After pulling new code with migrations

```bash
$ asgard db migrate
Running migration: 002_ontology_topic_extraction
  ✓ Migration 002_ontology_topic_extraction applied
✓ Database migrations completed
```

#### `asgard db status`
Shows which migrations have been applied and which are pending.

**Example output:**
```bash
$ asgard db status

Migration Status
================================================================================
✓ 001_support_variable_dimensions (applied: 2025-10-26 04:27:15.428951+00)
✓ 002_ontology_topic_extraction (applied: 2025-10-27 03:44:15.012345+00)

Summary: 2 applied, 0 pending
================================================================================
```

---

### Information

#### `asgard db info`
Shows comprehensive database information.

**Example output:**
```bash
$ asgard db info

HTM Database Information
================================================================================

Connection:
  Host: localhost
  Port: 5432
  Database: htm_development
  User: postgres

PostgreSQL Version:
  PostgreSQL 17.x

Extensions:
  pg_trgm (1.6)
  plpgsql (1.0)
  vector (0.8.1+)

HTM Tables:
  nodes: 42 rows
  tags: 156 rows
  robots: 3 rows
  file_sources: 5 rows
  schema_migrations: 2 rows

Database Size: 14 MB
================================================================================
```

#### `asgard db verify`
Connects to the database and reports the pgvector version; exits with status 1 when the connection fails.

**Example output:**
```bash
$ asgard db verify
Verifying HTM database connection (development)...
  Host: localhost
  Port: 5432
  Database: htm_development
  User: dewayne
  ✓ pgvector version: 0.8.1
✓ Connection successful!
```

#### `asgard db stats`
Record counts for every HTM table, the robots with the most nodes and the largest root tag categories.

#### `asgard db schema_dump` / `asgard db schema_load`
Dump the current schema to `db/schema.sql`, or load it from there.

---

### Utilities

#### `asgard db console`
Opens an interactive PostgreSQL console (psql).

**What it does:**
- Launches `psql` connected to your HTM database
- Uses connection parameters from `HTM_DATABASE__URL` or `.envrc`
- Allows you to run SQL queries directly

**Example:**
```bash
$ asgard db console
psql (17.6)
SSL connection (protocol: TLSv1.3, cipher: TLS_AES_256_GCM_SHA384, compression: off, ALPN: none)
Type "help" for help.

htm_development=> SELECT COUNT(*) FROM nodes;
 count
-------
    42
(1 row)

htm_development=> \d nodes
htm_development=> \q
```

#### `asgard db seed`
Seeds the database with sample data.

**What it does:**
- Creates a sample robot
- Adds 3 sample nodes with different topics
- Useful for testing or demos

**Example:**
```bash
$ asgard db seed
Seeding database with sample data...
  Creating sample nodes...
✓ Database seeded with 3 sample nodes
```

---

### Destructive Operations

⚠️ **WARNING**: These tasks delete data and cannot be undone!

#### `asgard db drop [--yes]`
Drops all HTM tables, functions, triggers, and views.

**What it does:**
- Drops tables: nodes, tags, robots, operations_log, schema_migrations
- Drops ontology functions and triggers
- Drops views: ontology_structure, topic_relationships

**Safety:** Prompts for confirmation ("yes" must be typed) unless `--yes` is given

```bash
$ asgard db drop
Are you sure you want to drop all tables? This cannot be undone! (yes/no): yes
Dropping HTM tables...
  ✓ Dropped nodes
  ✓ Dropped tags
  ✓ Dropped robots
  ✓ Dropped operations_log
  ✓ Dropped schema_migrations
  ✓ Dropped ontology functions and triggers
  ✓ Dropped ontology views
✓ All HTM tables dropped
```

#### `asgard db reset [--yes]`
Drops all HTM tables and sets the schema up again (`drop` + `setup`), then dumps `db/schema.sql`. Asks first unless `--yes`.

**When to use:** Development only, to start fresh

```bash
$ asgard db reset
# Runs drop (with confirmation) then setup
```

#### `asgard db purge_all`
Permanently removes all soft-deleted records from all tables.

**What it does:**
- Removes soft-deleted nodes, node_tags, and robot_nodes
- Removes orphaned join table entries (pointing to non-existent nodes)
- Removes orphaned propositions (where source_node_id no longer exists)
- Removes orphaned robots (with no associated memory nodes)
- Deletes in correct order for referential integrity

**Safety:** Prompts for confirmation before deletion

```bash
$ asgard db purge_all

HTM Purge All Soft-Deleted Records
============================================================

Soft-deleted records by table:
  nodes                       23
  node_tags                   45
  robot_nodes                 23

Orphaned records:
  propositions                 5  (source node no longer exists)
  node_tags                    0  (pointing to missing nodes)
  robot_nodes                  0  (pointing to missing nodes)
  robots                       2  (no associated memory nodes)
  ----------------------------------------
  Total                       98

WARNING: This permanently deletes records and cannot be undone!
Type 'yes' to continue with hard delete: yes

Purging records...

Purge complete!
```

---

## Environment Variables

All tasks require database configuration via environment variables. Use one of these methods:

### Method 1: direnv (Recommended)
```bash
# One-time setup
cd /path/to/htm
direnv allow

# Variables are automatically loaded from .envrc
asgard db info
```

### Method 2: Manual Export
```bash
export HTM_DATABASE__URL="postgresql://user:password@host:port/dbname?sslmode=require"
asgard db info
```

### Method 3: Source Credentials File
```bash
source ~/.envrc    # Load environment from credentials file
asgard db info
```

---

## Common Workflows

### Initial Project Setup
```bash
cd /path/to/htm
direnv allow
bundle install
asgard db setup
asgard db seed          # Optional: add sample data
asgard db info          # Verify setup
```

### After Pulling New Code
```bash
git pull
asgard db status        # Check for new migrations
asgard db migrate       # Run pending migrations
```

### Development Reset
```bash
asgard db reset         # Drop and set up again (type 'yes', or pass --yes)
asgard db seed          # Re-add sample data
```

### Debugging
```bash
asgard db info          # Check database state
asgard db status        # Check migration status
asgard db console       # Open psql for SQL queries
```

### Production Deployment
```bash
# NEVER use reset or drop in production!
asgard db migrate       # Run new migrations only
```

---

## Troubleshooting

### "Database configuration not found"
- Run `direnv allow` in the project directory
- Or manually export `HTM_DATABASE__URL`
- Verify: `echo $HTM_DATABASE__URL`

### "Connection refused"
- Check database is running
- Verify host/port in `HTM_DATABASE__URL`
- Test: `asgard db verify`

### "Extension not found"
- Enable required extensions manually: `psql $HTM_DATABASE__URL -c "CREATE EXTENSION IF NOT EXISTS vector;"`
- Check with: `asgard db info`
- Extensions needed: pgvector, pg_trgm

### Migrations not running
- Check migration files exist: `ls -la db/migrate/`
- Verify migrations table: `asgard db console` then `SELECT * FROM schema_migrations;`
- Force re-run: `asgard db drop` then `asgard db setup`

---

## Rebuild Tasks

Both ask for confirmation, then call the configured LLM for every node, so they can take a long time.

- `asgard db rebuild_embeddings` clears every embedding and regenerates them.
- `asgard db rebuild_propositions` deletes every proposition node and extracts them again from the non-proposition nodes.

To fill in only what is missing, use `asgard enrich process_embeddings`, `process_tags`, `process_propositions` or `process_all`.

## See Also

- [Asgard Tasks Reference](development/asgard-tasks.md) - every HTM task, including the rake-to-asgard mapping
- [Using HTM's Asgard Tasks in Your Application](using_asgard_tasks_in_your_app.md)
- [Database Naming Convention](database/naming-convention.md)
