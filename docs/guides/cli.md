# Command Line (`htm`)

The `htm` executable ships with the gem. `htm mcp` starts the [MCP server](mcp-server.md); the other commands manage the database, enrichment, loaded files, robot teams and tags from the terminal. From a checkout of the HTM repository, run it as `bundle exec bin/htm ...`.

```bash
htm help                 # every command
htm help mcp             # one command
htm db help              # one group's commands
htm db help setup        # one command in a group
htm tree                 # every command, as a tree
```

Options go after the command (`htm db drop --yes`); positional arguments are plain words (`htm tags tree database`).

## Top-Level Commands

| Command | What it does |
|---------|--------------|
| `htm mcp` | Start the MCP server on stdio, for Claude Desktop and other MCP clients |
| `htm config` | Print the default configuration (YAML), a starting point for a `--config` file |
| `htm env` | List the environment variables that configure HTM |
| `htm version` | Show the HTM version (also `htm --version`, `htm -v`) |
| `htm help [COMMAND]` | Describe the commands, or one command |
| `htm tree` | Print a tree of every command |
| `htm db SUBCOMMAND` | [Database](#database-htm-db) |
| `htm enrich SUBCOMMAND` | [Node enrichment](#enrichment-htm-enrich) |
| `htm files SUBCOMMAND` | [File loading](#file-loading-htm-files) |
| `htm robots SUBCOMMAND` | [Robot teams](#robot-teams-htm-robots) |
| `htm tags SUBCOMMAND` | [Tags](#tags-htm-tags) |

Running `htm` with no arguments prints the help; it does not start the server.

## Configuration File (`-c`, `--config`)

Every command accepts `-c PATH` / `--config PATH` to load a YAML config file. Its `defaults` section is merged with the section for the current environment, on top of HTM's bundled defaults and environment variables.

```bash
htm config > my_htm.yml        # start from the defaults
htm mcp --config my_htm.yml    # start the MCP server with it
htm db stats -c my_htm.yml
```

Without `--config`, HTM reads its configuration the usual way (bundled defaults, `~/.config/htm/htm.yml`, `./config/htm.yml`, `HTM_*` environment variables). `htm env` lists the variables; see the [Configuration guide](configuration.md).

## Choosing the Database

Every `db`, `enrich`, `files`, `robots` and `tags` command works on the database of the current environment, `HTM_ENV` > `RAILS_ENV` > `RACK_ENV` > `development`, named `{service}_{environment}` (`htm_development`, `htm_test`). `HTM_DATABASE__URL` overrides the connection and must still follow the [naming convention](../database/naming-convention.md).

```bash
HTM_ENV=test htm db create     # creates htm_test
HTM_ENV=test htm db setup
HTM_ENV=test htm db reset --yes
```

The connection comes from `HTM_DATABASE__URL` (or the other `HTM_DATABASE__*` variables), exported in the shell, loaded by direnv from `.envrc`, or set in a `--config` file:

```bash
export HTM_DATABASE__URL="postgresql://user:password@localhost:5432/htm_development"
htm db info
```

---

## Database (`htm db`)

| Command | What it does |
|---------|--------------|
| `db create` | Create the database if it doesn't exist and enable pgvector and pg_trgm |
| `db setup [--dump-schema]` | Verify extensions, create the schema and run migrations; `--dump-schema` writes `db/schema.sql` afterwards |
| `db migrate` | Run pending migrations |
| `db status` | List applied and pending migrations |
| `db verify` | Connect and report the pgvector version; exits 1 on failure |
| `db info` | Connection, PostgreSQL version, extensions, table row counts and database size |
| `db stats` | Record counts per table, the top robots by node count and the top root tag categories |
| `db console` | Open `psql` on the database |
| `db seed` | Load the sample data in `db/seed_data/` |
| `db schema_dump` | Dump the current schema to `db/schema.sql` |
| `db schema_load` | Load the schema from `db/schema.sql` |
| `db drop [--yes]` | Drop all HTM tables; asks first unless `--yes` (`-y`) |
| `db reset [--yes]` | Drop all HTM tables, set the schema up again and dump it; asks first unless `--yes` (`-y`) |
| `db rebuild_embeddings` | Clear every embedding and regenerate them through the LLM (asks first) |
| `db rebuild_propositions` | Delete every proposition node and extract them again through the LLM (asks first) |
| `db purge_all` | Permanently delete soft-deleted nodes, node_tags and robot_nodes, plus orphaned propositions, join rows and robots (asks first; irreversible) |

### Setup

```bash
$ htm db create
$ htm db setup
✓ pgvector version: 0.8.1+
✓ pg_trgm version: 1.6
Creating HTM schema...
✓ Schema created
✓ HTM database schema created successfully
```

`db migrate` runs only the migrations in `db/migrate/` not yet recorded in `schema_migrations`; `db status` lists both:

```bash
$ htm db status

Migration Status
================================================================================
✓ 001_support_variable_dimensions (applied: 2025-10-26 04:27:15.428951+00)
✓ 002_ontology_topic_extraction (applied: 2025-10-27 03:44:15.012345+00)

Summary: 2 applied, 0 pending
================================================================================
```

### Information

```bash
$ htm db verify
Verifying HTM database connection (development)...
  Host: localhost
  Port: 5432
  Database: htm_development
  User: dewayne
  ✓ pgvector version: 0.8.1
✓ Connection successful!
```

```bash
$ htm db info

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

`db console` launches `psql` with the same connection parameters:

```bash
$ htm db console
htm_development=> SELECT COUNT(*) FROM nodes;
```

### Destructive Commands

⚠️ **WARNING**: `drop`, `reset`, `rebuild_*` and `purge_all` delete data and cannot be undone. Never run `drop` or `reset` in production.

`db drop` and `db reset` ask you to type `yes` unless given `--yes`. `db rebuild_embeddings` and `db rebuild_propositions` ask first, then call the configured LLM for every node, so they can take a long time. To fill in only what is missing, use `htm enrich process_embeddings`, `process_tags`, `process_propositions` or `process_all`.

`db purge_all` lists what it would delete before asking:

```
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
Type 'yes' to continue with hard delete:
```

---

## Enrichment (`htm enrich`)

HTM's background jobs give each node an embedding, tags and (when enabled) propositions. These commands catch up on, inspect and redo that work.

| Command | What it does |
|---------|--------------|
| `enrich stats` | Embedding and tag coverage, tag depth breakdown, average tags per node |
| `enrich process_embeddings` | Generate embeddings for nodes that have none |
| `enrich process_tags` | Extract tags for nodes that have none (parents included: `a:b:c` also links `a` and `a:b`) |
| `enrich process_propositions` | Extract propositions from nodes no proposition points back to |
| `enrich process_all` | The three above, in that order |
| `enrich reprocess_embeddings` | Regenerate every node's embedding (asks first) |
| `enrich failed` | Nodes over an hour old still without an embedding or tags |
| `enrich clear_all` | Clear every embedding and tag, for testing (asks first) |

---

## File Loading (`htm files`)

| Command | What it does |
|---------|--------------|
| `files load PATH [--force]` | Load a markdown file into long-term memory; `--force` reloads an unchanged file |
| `files load_dir PATH [PATTERN] [--force]` | Load every file matching PATTERN (default `**/*.md`) under PATH |
| `files list` | Every loaded file with its chunk count and sync state |
| `files info PATH` | One loaded file: size, sync state, frontmatter and chunk previews |
| `files unload PATH` | Soft delete the file's chunks |
| `files sync` | Reload every loaded file that changed on disk |
| `files stats` | Files, chunks, files needing sync, missing files |

```bash
htm files load docs/guide.md
htm files load_dir docs/ "**/*.md" --force
htm files sync
```

See [Loading Files](file-loading.md).

---

## Robot Teams (`htm robots`)

The [robot teams](robot-teams.md) that maintain long-term memory. TEAMS are any of `tag_curator`, `consolidator`, `contradiction_detector` and `archivist`; none means `robots.teams` from the configuration.

| Command | What it does |
|---------|--------------|
| `robots work [TEAMS...]` | Keep the teams working on memory until interrupted (Ctrl-C) |
| `robots once [TEAMS...]` | Give each team one batch, then exit |
| `robots status [TEAMS...]` | How many cases wait for each team (SQL only, no LLM calls) |

```bash
htm robots work
htm robots once tag_curator
htm robots status
```

---

## Tags (`htm tags`)

Each export command takes an optional tag prefix.

| Command | What it does |
|---------|--------------|
| `tags tree [PREFIX]` | Print the tag hierarchy as a text tree |
| `tags mermaid [PREFIX]` | Write a Mermaid flowchart to `tags.md` |
| `tags svg [PREFIX]` | Write an SVG diagram (dark theme, transparent background) to `tags.svg` |
| `tags export [PREFIX]` | Write `tags.txt`, `tags.md` and `tags.svg` |
| `tags graph [PREFIX] [-o FILE] [--title TEXT]` | Write an interactive force-directed graph of the nodes under PREFIX and their shared-tag links (`node_relationships`) to one HTML file (default `tags_graph.html`). The data and d3 are embedded, so it opens from disk; if d3 cannot be downloaded the page loads it from the CDN |
| `tags rebuild` | Delete every tag and extract them again for every node through the LLM (asks first) |
| `tags restore_plurals [PREFIX] [--apply]` | List tags whose plural names the old singularizer trimmed (`alchemycm`, `ruby-on-rail`); `--apply` renames them, subtrees included |
| `tags cleanup` | Soft delete node_tags rows of deleted nodes and tags with no active nodes (asks first) |

```bash
$ htm tags tree database
HTM Tags Tree (prefix: database)
========================================
+-- database
    +-- postgresql
        +-- extensions

Total tags: 3
```

---

## Common Workflows

```bash
# First-time setup
htm db create
htm db setup
htm db seed            # optional sample data
htm db info

# After upgrading HTM
htm db status
htm db migrate

# Development reset
htm db reset --yes
htm db seed

# Production: migrations only, never reset or drop
htm db migrate
```

## Troubleshooting

### "Database configuration not found"
- Export `HTM_DATABASE__URL`, run `direnv allow`, or pass `--config FILE`
- Verify: `echo $HTM_DATABASE__URL`

### "Connection refused"
- Check that PostgreSQL is running
- Verify host and port in `HTM_DATABASE__URL`
- Test: `htm db verify`

### "Extension not found"
- `htm db create` enables pgvector and pg_trgm; or enable them by hand: `psql $HTM_DATABASE__URL -c "CREATE EXTENSION IF NOT EXISTS vector;"`
- Check with `htm db info`

### Migrations not running
- Check applied migrations: `htm db status`, or `htm db console` then `SELECT * FROM schema_migrations;`
- Start over (development only): `htm db reset`

## See Also

- [MCP Server](mcp-server.md)
- [Configuration](configuration.md)
- [Database Naming Convention](../database/naming-convention.md)
- [Asgard Tasks (developing HTM)](../development/asgard-tasks.md)
