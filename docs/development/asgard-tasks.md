# HTM Asgard Tasks Reference

HTM's maintenance tasks are [asgard](https://github.com/MadBomber/asgard) tasks defined in `.loki` files. There is no Rakefile.

The tasks come in two sets:

| Set | Where | Who gets them |
|-----|-------|---------------|
| `db`, `enrich`, `files`, `tags` | `lib/htm/loki/*.loki` (shipped in the gem) | Any application that imports them, and this repository |
| `test`, `test_check`, `test_verbose`, `stats`, `examples`, `doc` additions | `test.loki`, `examples.loki`, `doc.loki` at the repository root | Only people working on HTM itself |

The repository's `.loki` also imports the shared development tasks from the sibling [`dev`](https://github.com/MadBomber/dev) repository (gem `build`/`install`/`release`, `quality` and its `*_check` gates, `rubocop_fix`, git helpers, and the MkDocs `doc` group) when that repository sits beside this one.

## Quick Reference

```bash
asgard help                    # every task
asgard db help                 # one group's tasks
asgard tree                    # every task, grouped

asgard db setup                # first-time database setup
asgard db migrate              # run pending migrations
asgard test                    # run the test suite against htm_test
asgard doc all                 # generate all documentation, build and serve the site
```

Options go after the task name (`asgard db drop --yes`); positional arguments are plain words (`asgard tags tree database`).

## Using the Tasks in Your Application

```ruby
# Your application's .loki
require "htm/loki"
import "#{Asgard.glob_escape(HTM.loki_dir)}/*.loki"
```

`require "htm/loki"` loads only `HTM.loki_dir`; HTM itself loads the first time a task needs it, so `asgard help` stays fast. See [Using HTM's Asgard Tasks in Your Application](../using_asgard_tasks_in_your_app.md).

Without a `.loki` file, `htm_mcp tasks ...` runs the same tasks: `htm_mcp tasks db stats` is `asgard db stats`.

## Choosing the Database

Every `db`, `enrich`, `files` and `tags` task works on the database of the current environment, `HTM_ENV` > `RAILS_ENV` > `RACK_ENV` > `development`, named `<service>_<environment>` (`htm_development`, `htm_test`). `HTM_DATABASE__URL` overrides the connection, and must still follow the [naming convention](../database/naming-convention.md).

```bash
HTM_ENV=test asgard db create
HTM_ENV=test asgard db setup
HTM_ENV=test asgard db reset --yes
```

---

## Database Tasks (`asgard db ...`)

| Task | What it does |
|------|--------------|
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
| `db drop [--yes]` | Drop all HTM tables; asks first unless `--yes` |
| `db reset [--yes]` | Drop all HTM tables, set the schema up again and dump it; asks first unless `--yes` |
| `db rebuild_embeddings` | Clear every embedding and regenerate them through the LLM (asks first) |
| `db rebuild_propositions` | Delete every proposition node and extract them again through the LLM (asks first) |
| `db purge_all` | Permanently delete soft-deleted nodes, node_tags and robot_nodes, plus orphaned propositions, join rows and robots (asks first; irreversible) |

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

`db purge_all` lists what it would delete before asking:

```
HTM Purge All Soft-Deleted Records
============================================================

Soft-deleted records by table:
  nodes                       12
  node_tags                   30
  robot_nodes                 12

Orphaned records:
  propositions                 4  (source node no longer exists)
  node_tags                    0  (pointing to missing nodes)
  robot_nodes                  0  (pointing to missing nodes)
  robots                       1  (no associated memory nodes)
  ----------------------------------------
  Total                       59

WARNING: This permanently deletes records and cannot be undone!
Type 'yes' to continue with hard delete:
```

---

## Enrichment Tasks (`asgard enrich ...`)

HTM's background jobs give each node an embedding, tags and (when enabled) propositions. These tasks catch up on, inspect and redo that work. (The group is named `enrich` because asgard's own `jobs` command manages background shell jobs.)

| Task | What it does |
|------|--------------|
| `enrich stats` | Embedding and tag coverage, tag depth breakdown, average tags per node |
| `enrich process_embeddings` | Generate embeddings for nodes that have none |
| `enrich process_tags` | Extract tags for nodes that have none (parents included: `a:b:c` also links `a` and `a:b`) |
| `enrich process_propositions` | Extract propositions from nodes no proposition points back to |
| `enrich process_all` | The three above, in that order |
| `enrich reprocess_embeddings` | Regenerate every node's embedding (asks first) |
| `enrich failed` | Nodes over an hour old still without an embedding or tags |
| `enrich clear_all` | Clear every embedding and tag, for testing (asks first) |

---

## Tag Tasks (`asgard tags ...`)

Each export task takes an optional tag prefix.

| Task | What it does |
|------|--------------|
| `tags tree [PREFIX]` | Print the tag hierarchy as a text tree |
| `tags mermaid [PREFIX]` | Write a Mermaid flowchart to `tags.md` |
| `tags svg [PREFIX]` | Write an SVG diagram (dark theme, transparent background) to `tags.svg` |
| `tags export [PREFIX]` | Write `tags.txt`, `tags.md` and `tags.svg` |
| `tags graph [PREFIX] [-o FILE] [--title TEXT]` | Write an interactive force-directed graph of the nodes under PREFIX and their shared-tag links (`node_relationships`) to one HTML file (default `tags_graph.html`). The data and d3 are embedded, so it opens from disk; if d3 cannot be downloaded the page loads it from the CDN |
| `tags rebuild` | Delete every tag and extract them again for every node through the LLM (asks first) |
| `tags restore_plurals [PREFIX] [--apply]` | List tags whose plural names the old singularizer trimmed (`alchemycm`, `ruby-on-rail`); `--apply` renames them, subtrees included |
| `tags cleanup` | Soft delete node_tags rows of deleted nodes and tags with no active nodes (asks first) |

```bash
$ asgard tags tree database
HTM Tags Tree (prefix: database)
========================================
+-- database
    +-- postgresql
        +-- extensions

Total tags: 3
```

---

## File Loading Tasks (`asgard files ...`)

| Task | What it does |
|------|--------------|
| `files load PATH [--force]` | Load a markdown file into long-term memory; `--force` reloads an unchanged file |
| `files load_dir PATH [PATTERN] [--force]` | Load every file matching PATTERN (default `**/*.md`) under PATH |
| `files list` | Every loaded file with its chunk count and sync state |
| `files info PATH` | One loaded file: size, sync state, frontmatter and chunk previews |
| `files unload PATH` | Soft delete the file's chunks |
| `files sync` | Reload every loaded file that changed on disk |
| `files stats` | Files, chunks, files needing sync, missing files |

```bash
asgard files load docs/guide.md
asgard files load_dir docs/ "**/*.md" --force
asgard files sync
```

---

## Repository-Only Tasks

These live at the root of the HTM repository and are not shipped in the gem.

### Tests (`test.loki`)

The shared `test`, `test_check` and `test_verbose` tasks are replaced so the suite always runs against the `htm_test` database: they set `HTM_ENV=test` and `HTM_DATABASE__URL=postgresql://$USER@localhost:5432/<service>_test` (service from `HTM_SERVICE__NAME`, default `htm`), warning when they override a `HTM_DATABASE__URL` that names another database.

| Task | What it does |
|------|--------------|
| `test [ARGS]` | Run every `test/**/*_test.rb`, or the files given; other ARGS pass to Minitest |
| `test_verbose [ARGS]` | The same with `-v` |
| `test_check` | The suite as a `quality` gate |
| `stats` | Library and test file and line counts |

```bash
asgard test
asgard test test/tag_service_test.rb -n /parent/
```

### Examples (`examples.loki`)

Every examples task uses the `htm_examples` database.

| Task | What it does |
|------|--------------|
| `examples setup` | Create `htm_examples` and set up its schema |
| `examples reset` | Drop its tables and set the schema up again |
| `examples` / `examples basic` | Run `examples/01_basic_usage.rb` |
| `examples timeframe_demo` | Run `examples/05_timeframe_demo.rb` |
| `examples all` | Run every standalone example |
| `examples status` | Connection and table counts of `htm_examples` |

### Documentation (`doc.loki`)

`doc.loki` adds HTM's own documentation tasks to the shared `doc` group, whose `install`, `build`, `serve` and `open` handle the MkDocs site.

| Task | What it does |
|------|--------------|
| `doc db` | Regenerate the as-built database docs in `docs/database/` with pgdd (needs Graphviz `dot`) |
| `doc yard` | Build the YARD API reference as Markdown in `docs/api/yard/` and write `docs/api/yard-reference.md` |
| `doc yard_server [PORT]` | Live-reload YARD server (default port 8808) |
| `doc yard_stats` | YARD documentation coverage |
| `doc fix_anchors` | Rewrite YARD anchors in `docs/api/yard/` for MkDocs |
| `doc clean` | Remove the generated YARD output |
| `doc all` | `doc db`, `doc yard`, then build and serve the site |

---

## From Rake to Asgard

| Rake | Asgard |
|------|--------|
| `rake htm:db:create` | `asgard db create` |
| `DUMP_SCHEMA=true rake htm:db:setup` | `asgard db setup --dump-schema` |
| `rake htm:db:migrate` / `status` / `verify` / `info` / `stats` / `console` / `seed` | `asgard db migrate` / `status` / `verify` / `info` / `stats` / `console` / `seed` |
| `CONFIRM=yes rake htm:db:drop` / `reset` | `asgard db drop --yes` / `reset --yes` |
| `rake htm:db:schema:dump` / `schema:load` | `asgard db schema_dump` / `schema_load` |
| `rake htm:db:rebuild:embeddings` / `rebuild:propositions` | `asgard db rebuild_embeddings` / `rebuild_propositions` |
| `rake htm:db:purge_all` | `asgard db purge_all` |
| `rake htm:db:tags:cleanup` | `asgard tags cleanup` |
| `rake htm:jobs:<task>` | `asgard enrich <task>` |
| `rake 'htm:tags:tree[database]'` (and `mermaid`, `svg`, `export`) | `asgard tags tree database` |
| `rake htm:tags:rebuild` | `asgard tags rebuild` |
| `rake 'htm:files:load[x.md]'`, `FORCE=true ...` | `asgard files load x.md`, `... --force` |
| `rake 'htm:files:load_dir[dir,**/*.md]'` | `asgard files load_dir dir "**/*.md"` |
| `rake htm:files:<list/info/unload/sync/stats>` | `asgard files <list/info/unload/sync/stats>` |
| `rake htm:doc:db` / `yard` / `all` / `clean` / `fix_anchors` | `asgard doc db` / `yard` / `all` / `clean` / `fix_anchors` |
| `rake htm:doc:build` / `serve` | `asgard doc build` / `serve` (shared `doc` group) |
| `rake htm:doc:server[port]` / `htm:doc:stats` | `asgard doc yard_server PORT` / `asgard doc yard_stats` |
| `rake test` | `asgard test` |
| `rake examples:<task>`, `rake example`, `rake timeframe_demo` | `asgard examples <task>`, `asgard examples`, `asgard examples timeframe_demo` |
| `rake stats` | `asgard stats` |
| `rake rubocop` / `rubocop_fix` / `flog_check` / `quality` | `asgard rubocop_check` / `rubocop_fix` / `flog_check` / `quality` (shared) |
| `rake build` / `install` / `release` | `asgard build` / `install` / `release` (shared) |
| `htm_mcp rake <task>` | `htm_mcp tasks <group> <task>` |

## See Also

- [Using HTM's Asgard Tasks in Your Application](../using_asgard_tasks_in_your_app.md)
- [Database Tasks](../database_asgard_tasks.md)
- [asgard](https://madbomber.github.io/asgard)
