# HTM Asgard Tasks Reference

Working on HTM itself uses [asgard](https://github.com/MadBomber/asgard) tasks defined in `.loki` files at the repository root. There is no Rakefile. These tasks are for developing HTM only; they are not shipped in the gem.

HTM's operational commands (`db`, `enrich`, `files`, `robots`, `tags`) are not asgard tasks. They are subcommands of the `htm` executable, which is the htm-cli gem, a development dependency here. From a checkout, run them as `bundle exec htm db setup`, `bundle exec htm tags tree`, and so on. See the [Command Line reference](https://madbomber.github.io/htm-cli/).

| File | Tasks |
|------|-------|
| `test.loki` | `test`, `test_verbose`, `test_check`, `test_dbs`, `stats` |
| `bench.loki` | `bench setup`, `bench fetch`, `bench run`, `bench report`, `bench diff`, `bench pool`, `bench check` |
| `examples.loki` | `examples ...` |
| `doc.loki` | HTM's additions to the shared `doc` group |
| `htm_cli.loki` | No tasks: makes htm-cli loadable by the two above |
| `database_docs.loki` | No tasks: `HTM::DatabaseDocs`, the logic behind `doc db` |
| `yard_docs.loki` | No tasks: `HTM::YardDocs`, the logic behind `doc yard`, `doc fix_anchors` and `doc clean` |

The repository's `.loki` imports every `*.loki` file at the repository root (`import "*.loki"`; the glob skips `.loki` itself), so adding a task file needs no change to `.loki`: create a new root `*.loki` file and it loads. A file that needs another's helpers imports it directly, as `examples.loki` does `test.loki`, because the glob loads them alphabetically. `.loki` also imports the shared development tasks (gem `build`/`install`/`release`, `quality` and its `*_check` gates, `rubocop_fix`, git helpers, and the MkDocs `doc` group) through `repo_dev.loki`, a file in the directory above this repository that every HTM repository (htm, htm-cli) imports with `import_up "repo_dev.loki"`. It in turn imports the task files of the [`dev`](https://github.com/MadBomber/dev) repository, found by walking up from there. `examples.loki` and `doc.loki` reach HTM through `HTM::CLI::Support`, from the [htm-cli](https://github.com/MadBomber/htm-cli) gem, which provides the `htm_task` and `htm_admin` helpers. `htm_cli.loki` puts htm-cli on the load path for them (the sibling `../htm-cli` checkout when there is one, else the installed gem) instead of activating the gem, so a plain `asgard` works as well as `bundle exec asgard`.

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
HTM_ENV=test bundle exec htm db create
HTM_ENV=test bundle exec htm db setup
```

---

## Tests (`test.loki`)

The shared `test`, `test_check` and `test_verbose` tasks are replaced so the suite always runs against the `htm_test` database: they set `HTM_ENV=test` and `HTM_DATABASE__URL=postgresql://$USER@localhost:5432/<service>_test` (service from `HTM_SERVICE__NAME`, default `htm`), warning when they override a `HTM_DATABASE__URL` that names another database.

| Task | What it does |
|------|--------------|
| `test [ARGS]` | Run every `test/**/*_test.rb`, or the files given; other ARGS pass to Minitest |
| `test_verbose [ARGS]` | The same with `-v` |
| `test_check` | The suite as a `quality` gate, run in parallel with `parallel_tests` |
| `test_dbs [COUNT]` | Create or migrate the worker databases `htm2_test` .. `htmCOUNT_test` |
| `stats` | Library and test file and line counts |

```bash
asgard test
asgard test test/tag_service_test.rb -n /parent/
asgard test_dbs
```

`test_check` runs one process per worker (`PARALLEL_TEST_PROCESSORS`, else the CPU count capped at 8). Worker 1 uses `htm_test`; worker N uses `htmN_test`, because `test/test_helper.rb` sets its service name to `htmN` so the `{service}_{environment}` naming rule holds. Set `HTM_SERVICE__NAME` to run on another set of databases (`acme_test`, `acmeN_test`), for example in a second worktree. Before each run `test_check` creates a missing worker database and migrates one whose schema is behind `htm_test`'s; `test_dbs` does the same on demand.

## Benchmark (`bench.loki`)

The [recall benchmark](benchmark.md) always runs against `<service>_bench` (`htm_bench`): the tasks set `HTM_ENV=bench` and its database URL, and a run empties that database before and after it.

| Task | What it does |
|------|--------------|
| `bench setup` | Create `htm_bench` and set up its schema |
| `bench fetch` | Download LoCoMo to `bench/data/` and verify it (CC BY-NC 4.0: non-commercial use only) |
| `bench run [OPTIONS]` | Run the benchmark once (`bench/bin/run`); the options are those of `bench/bin/run --help` |
| `bench report [RUN] [RUN]` | Print the latest run's report, a given run's, or two runs side by side |
| `bench diff [--k N] [--fail-on-worse] RUN RUN` | List the questions whose evidence fell out of the first N results (default 5), or entered them, from the first run to the second |
| `bench pool [--label TEXT] RUN RUN ...` | Pool runs over different conversations, made with the same settings, into one result |
| `bench check` | Run the baseline and fail when it falls below `bench/thresholds.json` |

```bash
asgard bench setup
asgard bench fetch
asgard bench run --label baseline
asgard bench run --without-source vector --label no-vector
asgard bench report
asgard bench check
```

## Shared tasks (`../repo_dev.loki`)

| Task | What it does |
|------|--------------|
| `quality` | Run every `*_check` gate in parallel: `rubocop_check`, `reek_check` (fails on any smell `.reek.yml` does not accept), `flay_check`, `flog_check`, `scrap_check`, `typos_check`, `bundler_audit_check`, `fasterer_check`, `erb_lint_check`, `archspec_check`, `exhale_check`, `jscpd_check` and `test_check` |
| `rubocop_fix` / `typos_fix` | Auto-correct RuboCop offenses / spelling |
| `build` | `quality`, then build `pkg/htm-VERSION.gem` |
| `install` | `build`, then install the gem locally |
| `release` | From the release branch only: `build`, tag, push and `gem push` |
| `console` | IRB with the gem loaded |

## Examples (`examples.loki`)

Every examples task uses the `htm_examples` database.

| Task | What it does |
|------|--------------|
| `examples setup` | Create `htm_examples` and set up its schema |
| `examples reset` | Drop its tables and set the schema up again |
| `examples` / `examples basic` | Run `examples/01_basic_usage.rb` |
| `examples timeframe_demo` | Run `examples/05_timeframe_demo.rb` |
| `examples entities_demo` | Run `examples/13_entities_demo.rb` |
| `examples pubmed [OPTIONS]` | Run `examples/14_pubmed_rss/pubmed_rss.rb` against `htm_pubmed` (`--limit N`, `--query-only`, `--reset`) |
| `examples pubmed_atlas` | Explore `htm_pubmed` in the browser: `examples/15_pubmed_graph/app.rb` (`--port N`) |
| `examples pubmed_graph` | Draw `htm_pubmed` as a force-directed graph, in `examples/15_pubmed_graph/pubmed_graph.html` |
| `examples all` | Run every standalone example |
| `examples status` | Connection and table counts of `htm_examples` |

## Documentation (`doc.loki`)

`doc.loki` adds HTM's own documentation tasks to the shared `doc` group, whose `install`, `build`, `serve` and `open` handle the MkDocs site. The work is done by two classes in task files of their own, `HTM::DatabaseDocs` (`database_docs.loki`) and `HTM::YardDocs` (`yard_docs.loki`), which `doc.loki` imports. They are kept out of `lib/` because only developing HTM needs them: they are not in the gem.

| Task | What it does |
|------|--------------|
| `doc db` | Regenerate the as-built database docs in `docs/database/` with pgdd (needs Graphviz `dot`) |
| `doc yard` | Build the YARD API reference as Markdown in `docs/api/yard/` and write `docs/api/yard-reference.md` |
| `doc yard_server [PORT]` | Live-reload YARD server (default port 8808) |
| `doc yard_stats` | YARD documentation coverage |
| `doc fix_anchors` | Rewrite YARD anchors in `docs/api/yard/` for MkDocs |
| `doc clean` | Remove the generated YARD output |
| `doc all` | `doc db`, `doc yard`, then build and serve the site |


## See Also

- [Command Line (`htm`)](https://madbomber.github.io/htm-cli/)
- [asgard](https://madbomber.github.io/asgard)
