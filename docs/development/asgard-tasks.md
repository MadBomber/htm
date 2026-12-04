# HTM Asgard Tasks Reference

Working on HTM itself uses [asgard](https://github.com/MadBomber/asgard) tasks defined in `.loki` files at the repository root. There is no Rakefile. These tasks are for developing HTM only; they are not shipped in the gem.

HTM's operational commands (`db`, `enrich`, `files`, `robots`, `tags`) are not asgard tasks. They are subcommands of the `htm` executable, defined in `lib/htm/cli/*.rb` with their logic in `HTM::Admin` (`lib/htm/admin/*.rb`). From a checkout, run them as `bundle exec bin/htm db setup`, `bundle exec bin/htm tags tree`, and so on. See the [Command Line reference](../guides/cli.md).

| File | Tasks |
|------|-------|
| `test.loki` | `test`, `test_check`, `test_verbose`, `stats` |
| `examples.loki` | `examples ...` |
| `doc.loki` | HTM's additions to the shared `doc` group |

The repository's `.loki` imports every `*.loki` file at the repository root (`import "*.loki"`; the glob skips `.loki` itself), so adding a task file needs no change to `.loki`: create a new root `*.loki` file and it loads. A file that needs another's helpers imports it directly, as `examples.loki` does `test.loki`, because the glob loads them alphabetically. `.loki` also imports the shared development tasks from the sibling [`dev`](https://github.com/MadBomber/dev) repository (gem `build`/`install`/`release`, `quality` and its `*_check` gates, `rubocop_fix`, git helpers, and the MkDocs `doc` group) when that repository sits beside this one. `examples.loki` and `doc.loki` reach HTM through `HTM::CLI::Support` (`lib/htm/cli/support.rb`), which provides the `htm_task` and `htm_admin` helpers.

## Quick Reference

```bash
asgard help                    # every task
asgard tree                    # every task, grouped
asgard --doctor                # which file defines each task

asgard test                    # run the test suite against htm_test
asgard examples setup          # create and set up htm_examples
asgard doc all                 # generate all documentation, build and serve the site
asgard build                   # quality gate, then build the gem
```

Options go after the task name; positional arguments are plain words (`asgard doc yard_server 8809`).

The test database is created and set up with the `htm` CLI:

```bash
HTM_ENV=test bundle exec bin/htm db create
HTM_ENV=test bundle exec bin/htm db setup
```

---

## Tests (`test.loki`)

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

## Examples (`examples.loki`)

Every examples task uses the `htm_examples` database.

| Task | What it does |
|------|--------------|
| `examples setup` | Create `htm_examples` and set up its schema |
| `examples reset` | Drop its tables and set the schema up again |
| `examples` / `examples basic` | Run `examples/01_basic_usage.rb` |
| `examples timeframe_demo` | Run `examples/05_timeframe_demo.rb` |
| `examples all` | Run every standalone example |
| `examples status` | Connection and table counts of `htm_examples` |

## Documentation (`doc.loki`)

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

## From Rake

| Rake | Now |
|------|-----|
| `rake htm:db:create` | `htm db create` |
| `DUMP_SCHEMA=true rake htm:db:setup` | `htm db setup --dump-schema` |
| `rake htm:db:migrate` / `status` / `verify` / `info` / `stats` / `console` / `seed` | `htm db migrate` / `status` / `verify` / `info` / `stats` / `console` / `seed` |
| `CONFIRM=yes rake htm:db:drop` / `reset` | `htm db drop --yes` / `reset --yes` |
| `rake htm:db:schema:dump` / `schema:load` | `htm db schema_dump` / `schema_load` |
| `rake htm:db:rebuild:embeddings` / `rebuild:propositions` | `htm db rebuild_embeddings` / `rebuild_propositions` |
| `rake htm:db:purge_all` | `htm db purge_all` |
| `rake htm:db:tags:cleanup` | `htm tags cleanup` |
| `rake htm:jobs:<task>` | `htm enrich <task>` |
| `rake 'htm:tags:tree[database]'` (and `mermaid`, `svg`, `export`) | `htm tags tree database` |
| `rake htm:tags:rebuild` | `htm tags rebuild` |
| `rake 'htm:files:load[x.md]'`, `FORCE=true ...` | `htm files load x.md`, `... --force` |
| `rake 'htm:files:load_dir[dir,**/*.md]'` | `htm files load_dir dir "**/*.md"` |
| `rake htm:files:<list/info/unload/sync/stats>` | `htm files <list/info/unload/sync/stats>` |
| `rake htm:doc:db` / `yard` / `all` / `clean` / `fix_anchors` | `asgard doc db` / `yard` / `all` / `clean` / `fix_anchors` |
| `rake htm:doc:build` / `serve` | `asgard doc build` / `serve` (shared `doc` group) |
| `rake htm:doc:server[port]` / `htm:doc:stats` | `asgard doc yard_server PORT` / `asgard doc yard_stats` |
| `rake test` | `asgard test` |
| `rake examples:<task>`, `rake example`, `rake timeframe_demo` | `asgard examples <task>`, `asgard examples`, `asgard examples timeframe_demo` |
| `rake stats` | `asgard stats` |
| `rake rubocop` / `rubocop_fix` / `flog_check` / `quality` | `asgard rubocop_check` / `rubocop_fix` / `flog_check` / `quality` (shared) |
| `rake build` / `install` / `release` | `asgard build` / `install` / `release` (shared) |

## See Also

- [Command Line (`htm`)](../guides/cli.md)
- [asgard](https://madbomber.github.io/asgard)
