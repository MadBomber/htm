# Command Line (`htm`)

The `htm` executable ships with the gem. `htm mcp` starts the [MCP server](mcp-server.md); the other commands search, store and forget memories, and manage the database, enrichment, loaded files, robot teams and tags from the terminal. From a checkout of the HTM repository, run it as `bundle exec bin/htm ...`.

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
| `htm recall`, `remember`, `show`, `forget`, ... | [Memory](#memory) |
| `htm wm SUBCOMMAND` | [Working memory](#working-memory-htm-wm) |
| `htm db SUBCOMMAND` | [Database](#database-htm-db) |
| `htm enrich SUBCOMMAND` | [Node enrichment](#enrichment-htm-enrich) |
| `htm files SUBCOMMAND` | [File loading](#file-loading-htm-files) |
| `htm robots SUBCOMMAND` | [Robots and robot teams](#robots-htm-robots) |
| `htm tags SUBCOMMAND` | [Tags](#tags-htm-tags) |

Running `htm` with no arguments prints the help; it does not start the server.

## Memory

These commands search, store and change memories as a robot, the same operations the MCP server's tools offer.

| Command | What it does |
|---------|--------------|
| `recall QUERY...` (alias `search`) | Search memory; see [Searching](#searching) |
| `remember [TEXT...] [-t TAG...] [-m KEY:VALUE...]` | Store a memory. TEXT is the arguments, or stdin when omitted or `-`. Its embedding and tags are generated before the command returns. `--occurred-at`, `--occurred-until`, `--valid-from` and `--valid-until` set its [event time](event-time.md). `--supersedes ID... [--reason TEXT] [--transition removed\|restored\|changed]` retires the memories it replaces (see [Memory Timelines](timeline.md)). `--status asserted\|extracted\|inferred\|hypothesis`, `--confidence N` and `--evidence ID...` say how it is known (see [Epistemic Status](epistemic-status.md)) |
| `show ID` | One memory in full: content, tags, metadata, timestamps, access count, embedding dimension, source file, status (`current`, `superseded`, `merged`, `archived`, `deleted`), how it is known (status and confidence), its evidence and conflicts, and history links |
| `confirm ID -e ID... [--reason TEXT] [--confidence N]` | Mark an inferred memory or hypothesis asserted on the strength of the evidence memories |
| `first_mention QUERY... [-s STRATEGY] [-l N] [-t TIMEFRAME]` | When something was first mentioned, and whether memory can establish it: the earliest direct match, and any indirect matches that point earlier |
| `timeline QUERY...\|ID [-l N] [-s STRATEGY] [--depth N]` | How a memory changed: every state and each change between them, oldest first. An ID shows its history; a query (default `fulltext`, 5 matches) shows the history of each match |
| `related ID [-l N] [--min-weight W]` | Memories linked through shared tags, strongest link first |
| `forget ID... [--permanent] [-y]` | Soft delete memories (`htm restore` brings them back); `--permanent` deletes them for good (asks first unless `--yes`) |
| `forget --matching TEXT [--permanent] [-y]` | Forget every memory whose content contains TEXT (case-insensitive) |
| `restore ID...` | Restore soft-deleted memories |
| `deleted [-l N]` | Soft-deleted memories, newest deletions first |
| `purge [--days N \| --before TIME] [-y]` | Permanently delete memories soft-deleted more than N days (default 30) ago, or before an ISO8601 time (asks first) |
| `tag ID TAG...` | Add tags (`a:b:c` also adds `a` and `a:b`) |
| `untag ID TAG` | Remove one tag |
| `propositions [TEXT...] [--remember]` | Break text (or stdin) into atomic factual propositions with the LLM; `--remember` stores each one |
| `stats` | Counts: nodes, enrichment coverage, tags, robots, files, relationships |

Every memory command also takes:

| Option | Meaning |
|--------|---------|
| `-r`, `--robot NAME` | The robot to act as: whose working memory a recall or remember updates. Default `$HTM_ROBOT_NAME`, else `htm_cli` |
| `--json` | Print JSON instead of text (confirmation prompts go to stderr) |
| `--verbose` | Log HTM's activity to stderr (warnings are always logged there) |
| `--full` | Commands that list memories: print whole contents instead of 300-character previews |

### Searching

`htm recall` (or `htm search`) takes the query as its arguments, or from stdin.

| Option | Meaning |
|--------|---------|
| `-s`, `--strategy` | `hybrid` (default: vector similarity and full-text ranking combined), `vector` (by meaning; needs embeddings) or `fulltext` (keywords; works without an LLM) |
| `-l`, `--limit N` | Maximum results (default 10) |
| `-t`, `--timeframe` | `today`, `yesterday`, `last week`, `few days ago`, `last month`, ...; an ISO8601 date (that whole day); an ISO8601 range `START..END` (through the whole END day); or `auto` to take it from the query |
| `-m`, `--metadata KEY:VALUE...` | Only memories whose metadata contains every pair; values that read as JSON (`2`, `true`) match that type |
| `--time-axis` | What `--timeframe` reads: `event` (default: when the memory happened) or `recorded` (when it was stored) |
| `--as-of TIME` | Only memories whose state was true at TIME |
| `--history` | Follow each result with the earlier states it replaced, each noted `(superseded by #N on DATE, changed: reason)` |
| `--status STATUS...` | Only memories known these ways: `asserted`, `extracted`, `inferred`, `hypothesis` |
| `--min-confidence N` | Only memories at least N confident (0 to 1; unrated counts as 1) |
| `--relevance` | Rank by composite relevance (semantic, tag, recency, access) and show the score |
| `--boost TAG...` | Tags that raise relevance (with `--relevance`) |
| `--full` | Whole contents instead of previews |

```bash
htm recall pgvector
htm search "how are embeddings stored" -s vector -l 5 --full
htm recall deployment -t "last week" -m environment:production
htm recall "what did we decide last month about caching" -t auto
htm recall postgres --json | jq '.results[].id'
htm recall "Alice lives" --as-of 2024-12-31
htm recall "Alice lives" --history
htm recall Alice --status asserted extracted --min-confidence 0.8
htm show 42
```

```bash
$ htm recall pgvector -s fulltext -l 2
2 memories for "pgvector" (fulltext)

[7724]  2026-12-04 14:56  stated  score 1.0853
    tags: database, database:relational:postgresql:pgvector
    PostgreSQL stores embeddings with pgvector

[129]  2026-01-23 00:59  stated  score 0.2647
    tags: database:postgresql:extensions:pgvector
    pgvector debug test content
```

To find memories by tag instead, see `htm tags nodes` and `htm tags topic` under [Tags](#tags-htm-tags).

### Storing and Forgetting

```bash
htm remember "The API rate limit is 1000 requests a minute" -t api:rate-limiting
htm remember "User prefers dark mode" -m category:preference priority:high
git log -1 --format=%B | htm remember -t project:htm
htm remember "Deployed v2 to production" --occurred-at 2026-03-03
htm remember "Alice lives in Berlin" --valid-from 2025-06-01
htm remember "Alice lives in Munich" --supersedes 41 --reason "moved again" --transition changed
htm timeline 41
htm timeline where does Alice live
htm remember "Alice probably works remotely" --status inferred --confidence 0.6 --evidence 41 42
htm confirm 43 --evidence 44 --reason "Alice said so"
htm first_mention Alice moved to Munich
htm tag 42 decision:database
htm forget 42 43              # soft delete
htm restore 42 43
htm forget --matching "scratch note" --permanent --yes
htm purge --days 90
```

---

## Working Memory (`htm wm`)

A robot's working memory is its active context, built up by `remember` and `recall` across CLI runs and MCP sessions. These commands take `--robot`, `--json` and `--verbose`.

| Command | What it does |
|---------|--------------|
| `wm list [--full]` | The robot's working memory, most recently remembered first |
| `wm context [-s balanced\|recent\|frequent] [--max-tokens N]` | The working memory as one context string for an LLM prompt; the text output is the context alone, ready to pipe |
| `wm clear` | Clear the working memory (the memories stay in long-term memory) |

```bash
htm wm list --robot coder
htm wm context --strategy recent > context.txt
```

---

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
| `db seed` | Run `db/seeds.rb`, which loads the sample markdown in `db/seed_data/` |
| `db schema_dump` | Dump the current schema to `db/schema.sql` |
| `db schema_load` | Load the schema from `db/schema.sql` |
| `db drop [--yes]` | Drop all HTM tables; asks first unless `--yes` (`-y`) |
| `db reset [--yes]` | Drop all HTM tables, set the schema up again and dump it to `db/schema.sql`; asks first unless `--yes` (`-y`) |
| `db rebuild_embeddings` | Clear every embedding and regenerate them through the LLM (asks first) |
| `db rebuild_propositions` | Delete every proposition node and extract them again through the LLM (asks first) |
| `db purge_all` | Permanently delete soft-deleted nodes, node_tags and robot_nodes, plus orphaned propositions, join rows and robots (asks first; irreversible) |

### Setup

```bash
$ htm db create
$ htm db setup
Running Sequel migrations...
HTM database schema created successfully
```

`db migrate` runs only the migrations in `db/migrate/` not yet recorded in `schema_migrations`; `db status` lists both:

```bash
$ htm db status

Migration Status
====================================================================================================
[x] 00001_enable_extensions
[x] 00002_create_robots
...
[x] 00013_create_node_links
[ ] 00014_add_epistemic_status

Summary: 13 applied, 1 pending
====================================================================================================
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

HTM Database Information (development)
================================================================================

Connection:
  Environment: development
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
  node_tags: 130 rows
  node_relationships: 210 rows
  node_links: 6 rows
  tags: 156 rows
  robots: 3 rows
  robot_nodes: 45 rows
  file_sources: 5 rows
  schema_migrations: 14 rows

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

## Robots (`htm robots`)

`robots list [-l N]` lists the robots sharing memory (the hive mind), most recently active first, with their node counts. It takes `--json`.

The other commands run the [robot teams](robot-teams.md) that maintain long-term memory. TEAMS are any of `tag_curator`, `consolidator`, `contradiction_detector` and `archivist`; none means `robots.teams` from the configuration.

| Command | What it does |
|---------|--------------|
| `robots work [TEAMS...]` | Keep the teams working on memory until interrupted (Ctrl-C) |
| `robots once [TEAMS...]` | Give each team one batch, then exit |
| `robots status [TEAMS...]` | How many cases wait for each team (SQL only, no LLM calls) |

```bash
htm robots list
htm robots work
htm robots once tag_curator
htm robots status
```

---

## Tags (`htm tags`)

The search commands take `--json` and `--robot`; the commands that list memories take `--full`. Each export command takes an optional tag prefix.

| Command | What it does |
|---------|--------------|
| `tags list [PREFIX]` | Every tag (or those under PREFIX) with how many memories carry it |
| `tags search QUERY [--min-similarity S]` | Tags whose names resemble QUERY (typo-tolerant trigram match) |
| `tags popular [-l N] [-t TIMEFRAME]` | The most used tags |
| `tags pairs [--min-shared N]` | Pairs of tags used together on the same memories |
| `tags nodes TAG... [--match any\|all] [-t TIMEFRAME]` | Memories carrying any (or all) of the tags, most relevant first |
| `tags topic TOPIC [--exact\|--fuzzy]` | Memories under a topic: tags starting with TOPIC, exactly TOPIC, or resembling it |
| `tags tree [PREFIX]` | Print the tag hierarchy as a text tree |
| `tags mermaid [PREFIX]` | Write a Mermaid flowchart to `tags.md` |
| `tags svg [PREFIX]` | Write an SVG diagram (dark theme, transparent background) to `tags.svg` |
| `tags export [PREFIX]` | Write `tags.txt`, `tags.md` and `tags.svg` |
| `tags graph [PREFIX] [-o FILE] [--title TEXT]` | Write an interactive force-directed graph of the nodes under PREFIX and their shared-tag links (`node_relationships`) to one HTML file (default `tags_graph.html`). The data and d3 are embedded, so it opens from disk; if d3 cannot be downloaded the page loads it from the CDN |
| `tags rebuild` | Delete every tag and extract them again for every node through the LLM (asks first) |
| `tags restore_plurals [PREFIX] [--apply]` | List tags whose plural names the old singularizer trimmed (`alchemycm`, `ruby-on-rail`); `--apply` renames them, subtrees included |
| `tags cleanup` | Soft delete node_tags rows of deleted nodes and tags with no active nodes (asks first) |

```bash
htm tags search postgrsql
htm tags nodes database:postgresql performance --match all
htm tags topic database -l 5
```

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
