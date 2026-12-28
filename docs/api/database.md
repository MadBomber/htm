# Database Class

Database schema setup and configuration utilities for HTM.

## Overview

`HTM::Database` provides class methods for setting up the HTM database schema, building PostgreSQL connection configs, and running migrations. The `htm db` commands (`htm db setup`, `htm db migrate`, `htm db info`, ...) call them.

**Key Features:**

- Schema creation with Sequel migrations (`db/migrate/`)
- Schema dump and load (`db/schema.sql`)
- Connection configuration parsing

Queries at run time use the process-wide Sequel connection (`HTM.db`, opened by `HTM::SequelConfig` from the HTM configuration), not these config hashes.

## Class Definition

```ruby
class HTM::Database
  # All methods are class methods
  TABLES = %w[nodes node_tags node_relationships node_links tags robots robot_nodes
              file_sources entities entity_aliases node_entities recall_logs profile_entries
              schema_migrations]
end
```

---

## Class Methods

### `setup(db_url = nil, dump_schema: nil)` {: #setup }

Set up the HTM database schema: run every pending migration, then load the models.

```ruby
HTM::Database.setup(db_url = nil, dump_schema: nil)
```

#### Parameters

| Parameter | Type | Default | Description |
|-----------|------|---------|-------------|
| `db_url` | String, nil | `nil` | Database URL for the schema dump only; the migrations run on the connection from the HTM configuration (`HTM_DATABASE__URL` or `database.*`) |
| `dump_schema` | Boolean, nil | `nil` | `true` dumps the schema to `db/schema.sql` afterwards |

#### Returns

- `void`

#### Raises

- `Sequel::DatabaseConnectionError` - If the database cannot be reached
- `Sequel::DatabaseError` - If a migration fails (for example, a required extension is not installed)

#### Side Effects

- Connects to PostgreSQL (without loading the models; their tables may not exist yet)
- Creates the `schema_migrations` table if needed
- Runs each migration in `db/migrate/` not recorded there; the first creates the `vector` and `pg_trgm` extensions
- Loads the Sequel models
- Prints status messages to stdout

#### Examples

```ruby
# Use the configured database (HTM_DATABASE__URL or database.* settings)
HTM::Database.setup

# Also write db/schema.sql
HTM::Database.setup(dump_schema: true)
```

#### Output

```
Running Sequel migrations...
HTM: found 27 migration files
  --> Running 00001_enable_extensions...
      Completed
  ...
All migrations completed
HTM database schema created successfully
```

On a database that is already set up, each migration prints `[x] <name> (already migrated)`.

---

### `migrate()` {: #migrate }

Run pending migrations, HTM's first and then those of each registered extension, and load the models (`htm db migrate`). Returns `void`. `setup` runs them in the same order. One process migrates a database at a time; another waits.

#### Raises

- `HTM::MigrationError` - An extension's migration changed something that is not its own, one of a migration's assertions was not true, a file does not define exactly one `HTM::Migration`, or two files have the same number. The migration is rolled back and not recorded.
- Any error the migration raises. It is rolled back and not recorded.

### `register_extension(name, migrations:)` {: #register_extension }

Let a gem or an application keep tables of its own in HTM's database, made by the `HTM::Migration` files in the directory `migrations:`. They are named `<name>_*`, and `<name>_schema_migrations` records which migrations have run. See [Extensions](../guides/extensions.md).

```ruby
HTM::Database.register_extension :xyzzy, migrations: File.expand_path("db/migrate", __dir__)
```

Returns the `HTM::Database::Extension`. Raises `HTM::ValidationError` for a name that cannot be used or a directory that does not exist. `HTM::Database.extensions` lists the registered ones.

### `drift()` {: #drift }

Compare the live schema with `db/schema.sql`. Returns an array of changes, empty when there are none; `to_s` of each says what differs (`table nodes: column mood added (text)`). Tables of registered extensions are left out. See [Extensions](../guides/extensions.md#drift).

### `migration_status()` {: #migration_status }

Print every migration of HTM and of each registered extension, marked `[x]` when applied, and a count of applied and pending ones (`htm db status`). Returns `void`.

### `drop(db_url = nil, unregistered: :refuse)` {: #drop }

Drop every table of the registered extensions, then every table in `TABLES` and HTM's trigger functions (CASCADE) (`htm db drop`). A step that fails is reported and skipped. Raises `HTM::DatabaseError`, dropping nothing, when the database has tables of an extension that is not registered; `unregistered: :drop` [drops them too](../guides/extensions.md#when-a-process-has-not-registered-it). Raises `RuntimeError` ("Database configuration not found") without a configuration.

### `seed()` {: #seed }

Load `db/seeds.rb` (`htm db seed`). Prints an error and exits with status 1 if the file is missing.

### `dump_schema(db_url = nil, unregistered: :refuse)` {: #dump_schema }

Write the schema to `db/schema.sql` with `pg_dump --schema-only` (`htm db schema_dump`), without the tables of registered extensions. Raises `HTM::DatabaseError`, writing nothing, when the database has tables of an extension that is not registered; `unregistered: :leave_out` leaves them out too. Exits with status 1 if `pg_dump` fails.

### `load_schema(db_url = nil)` {: #load_schema }

Load `db/schema.sql` with `psql` (`htm db schema_load`). Exits with status 1 if the file is missing or `psql` fails.

### `info(db_url = nil)` {: #info }

Print the connection settings, PostgreSQL version, installed extensions, row counts of each table of HTM and of each registered extension, and the database size (`htm db info`).

For `drop`, `dump_schema`, `load_schema` and `info`, `db_url` names the database to use; without it they use `default_config`.

---

### `parse_connection_url(url)` {: #parse_connection_url }

Parse a PostgreSQL connection URL into a configuration hash.

```ruby
HTM::Database.parse_connection_url(url)
```

#### Parameters

| Parameter | Type | Description |
|-----------|------|-------------|
| `url` | String | PostgreSQL connection URL |

#### Returns

- `Hash` - Connection configuration
- `nil` - If url is nil

#### Raises

- `ArgumentError` - The URL cannot be parsed, its scheme is not `postgresql` or `postgres`, or it has no host or no database name

#### Hash Structure

```ruby
{
  host: "hostname",
  port: 5432,          # 5432 when the URL has no port
  dbname: "database_name",
  user: "username",    # URL-decoded
  password: "password",
  sslmode: "require"   # from the URL's sslmode parameter, default "prefer"
}
```

#### Examples

```ruby
# Standard PostgreSQL URL
url = 'postgresql://user:pass@localhost:5432/mydb'
config = HTM::Database.parse_connection_url(url)
# => {
#   host: "localhost",
#   port: 5432,
#   dbname: "mydb",
#   user: "user",
#   password: "pass",
#   sslmode: "prefer"
# }

# With SSL mode
url = 'postgresql://user:pass@host:5432/db?sslmode=require'
config = HTM::Database.parse_connection_url(url)
# => { ..., sslmode: "require" }

# Remote PostgreSQL URL
url = 'postgresql://myuser:secret@db.example.com:5432/htm_production?sslmode=require'
config = HTM::Database.parse_connection_url(url)
# => {
#   host: "db.example.com",
#   port: 5432,
#   dbname: "htm_production",
#   user: "myuser",
#   password: "secret",
#   sslmode: "require"
# }

# Nil handling
config = HTM::Database.parse_connection_url(nil)
# => nil
```

---

### `parse_connection_params()` {: #parse_connection_params }

Build configuration from individual environment variables.

```ruby
HTM::Database.parse_connection_params()
```

#### Returns

- `Hash` - Connection configuration
- `nil` - If `ENV['HTM_DATABASE__NAME']` not set

#### Environment Variables

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_DATABASE__HOST` | Database hostname | `'localhost'` |
| `HTM_DATABASE__PORT` | Database port | `5432` |
| `HTM_DATABASE__NAME` | Database name | *required* |
| `HTM_DATABASE__USER` | Database user | `nil` |
| `HTM_DATABASE__PASSWORD` | Database password | `nil` |
| `HTM_DATABASE__SSLMODE` | SSL mode | `'prefer'` |

#### Examples

```ruby
# Set environment variables
ENV['HTM_DATABASE__NAME'] = 'htm_development'
ENV['HTM_DATABASE__USER'] = 'postgres'
ENV['HTM_DATABASE__PASSWORD'] = 'secret'

config = HTM::Database.parse_connection_params()
# => {
#   host: "localhost",
#   port: 5432,
#   dbname: "htm_development",
#   user: "postgres",
#   password: "secret",
#   sslmode: "prefer"
# }

# Without HTM_DATABASE__NAME
ENV.delete('HTM_DATABASE__NAME')
config = HTM::Database.parse_connection_params()
# => nil
```

---

### `default_config()` {: #default_config }

Get the default database configuration.

```ruby
HTM::Database.default_config()
```

#### Returns

- `Hash` - Connection configuration (same keys as `parse_connection_url`)
- `nil` - If no configuration found

#### Priority Order

1. The HTM configuration (`HTM.config`), when it has a database URL or name. It reads `HTM_DATABASE__URL`, the `HTM_DATABASE__*` variables and config files; with components but no name, the name defaults to `{service_name}_{environment}` (e.g. `htm_development`)
2. `ENV['HTM_DATABASE__URL']` - Parse connection URL
3. `ENV['HTM_DATABASE__NAME']` - Parse individual params
4. `nil` - No configuration available

#### Examples

```ruby
# Using HTM_DATABASE__URL
ENV['HTM_DATABASE__URL'] = 'postgresql://user:pass@localhost/htm_development'
config = HTM::Database.default_config
# => { host: "localhost", port: 5432, dbname: "htm_development", ... }
```

`HTM.config` is built once per process, so set the environment before HTM first reads its configuration (or call `HTM.reset_configuration!`).

---

## Database Schema

For detailed database schema documentation, see:

- **[Database Schema Documentation](../development/schema.md)** - Query patterns, optimization tips, and best practices
- **[Database Tables Overview](../database/INDEX.md)** - Auto-generated table reference with ER diagram
- **[Naming Convention](../database/naming-convention.md)** - `{service_name}_{environment}` database names

### Quick Reference

| Table | Purpose |
|-------|---------|
| [robots](../database/robots.md) | Robot registry for multi-robot tracking |
| [nodes](../database/nodes.md) | Primary memory storage with vector embeddings, event time and epistemic status |
| [tags](../database/tags.md) | Hierarchical tag names for categorization |
| [robot_nodes](../database/robot_nodes.md) | Robot-to-node associations (hive mind, working memory) |
| [node_tags](../database/node_tags.md) | Node-to-tag associations |
| [node_links](../database/node_links.md) | Typed history and provenance links (`supersedes`, `merged_into`, `archived_into`, `derived_from`, ...) |
| [node_relationships](../database/node_relationships.md) | Weighted edges between nodes with similar embeddings or shared entities |
| [file_sources](../database/file_sources.md) | Source files loaded into memory |
| [entities](../database/entities.md) | People, organizations, projects and other entities the nodes mention |
| [entity_aliases](../database/entity_aliases.md) | Other names of an entity |
| [node_entities](../database/node_entities.md) | Node-to-entity mentions |
| `profile_entries` | Entries of the entity profiles |
| `recall_logs` | The recall log |
| [schema_migrations](../database/schema_migrations.md) | Applied migration versions |

### Required Extensions

| Extension | Purpose |
|-----------|---------|
| `vector` (pgvector) | `sparsevec` embeddings and HNSW vector search |
| `pg_trgm` | Trigram-based fuzzy text matching |

---

## Setup Process

### 1. Connect

`setup` opens the process-wide Sequel connection from the HTM configuration without loading the models.

### 2. Run Migrations

Each file in `db/migrate/` (`00001_enable_extensions.rb`, `00002_create_robots.rb`, ...) defines an `HTM::Migration` subclass. A migration whose version (the number before the first `_`) is not in `schema_migrations` is run with `#up` and recorded, in one transaction. The migrations create the extensions, tables, indexes, triggers and views.

### 3. Load Models

`HTM::SequelConfig.ensure_models_loaded!` loads `HTM::Models::*` now that their tables exist.

`db/schema.sql` is a `pg_dump` of the result (`htm db schema_dump`); `htm db schema_load` loads it with `psql` instead of running the migrations.

---

## Environment Configuration

### Local PostgreSQL (macOS)

```bash
export HTM_DATABASE__URL='postgresql://localhost/htm_development'
```

### Local PostgreSQL (with auth)

```bash
export HTM_DATABASE__URL='postgresql://user:pass@localhost:5432/htm_development'
```

### Remote PostgreSQL (with SSL)

```bash
export HTM_DATABASE__URL='postgresql://user:pass@db.example.com:5432/htm_production?sslmode=require'
```

### Docker PostgreSQL

```bash
export HTM_DATABASE__URL='postgresql://postgres:postgres@localhost:5432/htm_development'
```

---

## Usage Examples

### Initial Setup

```ruby
# First time setup
require 'htm'

HTM::Database.setup
# Runs every migration: extensions, tables, indexes, views

# Verify
HTM.db[:nodes].count
```

### Configuration Management

```ruby
# Get current config
config = HTM::Database.default_config

if config
  puts "Database: #{config[:dbname]}"
  puts "Host: #{config[:host]}"
  puts "Port: #{config[:port]}"
else
  puts "No database configuration found"
  puts "Please set HTM_DATABASE__URL or HTM_DATABASE__NAME environment variables"
end

# Test connection
begin
  puts "Connected: #{HTM.db.fetch('SELECT version()').get(:version)}"
rescue Sequel::DatabaseConnectionError => e
  puts "Connection failed: #{e.message}"
end
```

### Schema Migration

```ruby
# Show what has run
HTM::Database.migration_status

# Run whatever is pending
HTM::Database.migrate

# Which HTM tables exist
existing = HTM::Database::TABLES.select { HTM.db.table_exists?(it.to_sym) }
```

---

## Troubleshooting

### Extensions Not Available

```
Sequel::DatabaseError: PG::FeatureNotSupported: ERROR:  extension "vector" is not available
```

**Solution**: Install the extensions on the PostgreSQL server, then run `htm db setup` again:

```bash
# Ubuntu/Debian
sudo apt install postgresql-17-pgvector

# macOS with Homebrew
brew install pgvector
```

`pg_trgm` ships with PostgreSQL.

### Connection Refused

```
Sequel::DatabaseConnectionError: PG::ConnectionBad: connection to server at "localhost", port 5432 failed: Connection refused
```

**Solution**: Verify PostgreSQL is running and connection details:

```bash
# Check PostgreSQL status
pg_isready -h localhost -p 5432

# Test connection
psql -h localhost -U user -d dbname

# Verify environment
echo $HTM_DATABASE__URL

# Or let HTM check it
htm db verify
```

### Permission Denied

```
PG::InsufficientPrivilege: ERROR:  permission denied for schema public
```

**Solution**: Grant necessary permissions:

```sql
GRANT ALL ON SCHEMA public TO your_user;
GRANT ALL ON ALL TABLES IN SCHEMA public TO your_user;
```

---

## Best Practices

### 1. Use Environment Variables

```bash
# Good: configure the database in the environment
export HTM_DATABASE__URL='postgresql://user:pass@localhost/htm_development'
htm db setup
```

Avoid hard-coding credentials in application code.

### 2. Verify Extensions First

```ruby
required = %w[vector pg_trgm]
installed = HTM.db[:pg_available_extensions].select_map(:name)
missing = required - installed

if missing.any?
  puts "Missing extensions: #{missing.join(', ')}"
  puts "Please install before running setup"
  exit 1
end

HTM::Database.setup
```

### 3. Run Setup Once

```ruby
# Run setup in a migration or initial deployment
# Not on every application start

# Bad:
def initialize
  HTM::Database.setup  # Don't do this
  @htm = HTM.new
end

# Good:
# Run once during deployment:
# htm db setup -> HTM::Database.setup
```

### 4. Handle Missing Configuration

```ruby
config = HTM::Database.default_config

unless config
  raise "Database not configured. Please set HTM_DATABASE__URL environment variable. " \
        "See README.md for configuration instructions."
end
```

---

## See Also

- [HTM API](htm.md) - Main class that uses Database config
- [LongTermMemory API](long-term-memory.md) - Uses database for storage
- [Database Schema](../development/schema.md) - Query patterns, optimization tips, and best practices
- [Database Tables](../database/INDEX.md) - Auto-generated table reference with ER diagram
- [pgvector Documentation](https://github.com/pgvector/pgvector) - Vector search
- [pg_trgm Documentation](https://www.postgresql.org/docs/current/pgtrgm.html) - Trigram fuzzy matching
