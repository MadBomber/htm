# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [0.4.1] - 2027-01-01

### Fixed
- **A search by meaning finds all the memories it was asked for, also when the vector index does not** (#201). The HNSW index can answer with fewer memories than there are and says nothing about it: after many rows with one vector were rolled back or updated, and in a small namespace beside a large one. Every search that reads it now counts what it got. When that is fewer than asked for, and there are more, the vectors are compared without the index, in the same statement. This covers vector and hybrid recall, `count` and `facets`, the merge of near-duplicates, the relationships job, `Node#nearest_neighbors` and the robot teams. A full answer costs nothing more; `count` and `facets` by meaning take longer when a filter leaves few matches (96 ms before, 142 ms now, for 40 documents among 10,360 memories). Not covered: an index that returns enough memories, but not the nearest ones.
- **A robot team no longer marks a memory as reviewed because the index showed it no neighbors** (#201). Memories that were marked so before stay marked until they change.
- **`facets` no longer calls a count `:exact` that the index cut short** (#201). `:capped` now has one meaning: more than 1,000 memories are close enough.

### Added
- **`embedding_service:` of `recall`, `facets` and `count`** (#206) embeds the topic in place of HTM, so that an application which has the vector already needs no second call of the model.
- **`HTM::MetadataMatch`** (#207) joins conditions on different metadata keys by "or": `metadata: { room: ["hall", HTM::MetadataMatch.of(lacks: "room")] }`.
- **`node_ids:` of `recall`, `facets` and `count`** (#208) keeps a search to memories chosen before, in the SQL of every search, so that `limit` and the counts are right. An empty list matches nothing.
- **Reserved tags** (#202): tags an application owns, known by their prefix. `tag.reserved_prefixes` (`HTM_TAG__RESERVED_PREFIXES`) holds in every namespace, and `HTM.config.reserved_tag_prefixes`, a callable that is given the namespace, adds those of one. Models are not shown a reserved tag and cannot answer with one. The robot teams do not pair, merge or group by one, do not give one to a digest, do not show one in a brief and do not count one as a tag two memories share. `popular_tags` leaves them out as well. Nothing is reserved by default.
- **`HTM::TagPropagation.withdraw`** (#202) takes tags off the propositions of a memory that has lost them.
- **`HTM.config.prompt_text_filter`** (#205), a callable that every stored text, name and fact passes before it goes into a prompt or a robot team's brief. Unset by default.
- **`examples/16_narrowing_demo.rb`** (`asgard examples narrowing_demo`) walks through `count`, `facets`, `except:`, pages with `offset:` and `observe: false`, `distinct:` and a recall by its filters alone, with the full-text strategy and no model.

### Changed
- **The robot teams are shown stored text between `<material>` marks**, and are told that nothing in it is an instruction to them (#205). A text cannot write the closing mark itself (`HTM::Material`). This lessens what a memory can do to a robot; it does not end it. `NodeBrief.lines`, `EntityBrief.lines` and `ProfileBrief.lines` return the marks too. Measured with two local models on 52 made-up cases, four times each: 307 of 320 ordinary decisions were right both before and after, and with an order to the robot in a memory 76 of 96 before and 82 of 96 after.

## [0.4.0] - 2026-12-30

### Added
- `HTM::NodeView.recall_options` passes what narrows and pages a recall (`tags`, `tag_match`, `sources`, `observe`, `offset`, `distinct`), for htm-cli's `htm recall` and MCP `recall` tool; `HTM::NodeView.narrowing_options` gives those alone.
- **A step that failed for good leaves a record** (#192). `HTM::StepFailures` lists them (`list`, `node_ids`), runs them again (`run_again`, `enqueue`) and lists the nodes a step has neither stamped nor failed on (`missing`), on every job backend and in `RememberWorkflow`. A step that is done on a node is not recorded as failed on it; a failed rebuild of entities is, and runs again as a rebuild.
- **`job.permanent_failures: :fail`** (#192) raises a permanent failure to the ActiveJob or Sidekiq queue, without a retry, so the queue shows a failed job. The default, `:log`, ends the job normally, as before.
- **A proposition that cannot be stored is noted** on its source's stamp (`metadata.enrichment.propositions.left_out`), not only in the log.

### Upgrading from 0.3.0
- **Run `htm db migrate` before using the new code.** Migration `00027` adds the `step_failures` table, which storing a stamp now writes to.
- **Run `htm db migrate`, then `VACUUM nodes`** (in `psql`, as the table's owner). Migration `00024` drops two indexes and sets a fillfactor; the vacuum removes the copies that earlier recalls left in the vector index. `REINDEX INDEX CONCURRENTLY idx_nodes_embedding` is optional: it makes the index smaller, but the vacuum alone restores the search results. The migration does neither.

### Changed
- **Developed and tested on Ruby 4.1.0**: `.ruby-version` and the CI matrix name the release in place of `4.1.0-preview1`. Ruby 4.0 or later is still what the gem requires.
- **`recall` with a `nil` topic and no filter raises `HTM::ValidationError`** (#193). A blank String without a filter finds nothing and asks no model, whatever the strategy. With a filter, both list what it keeps.
- **`recall(metadata:)`: an Array now means one of its values** (#193), and a single value also matches a stored list that holds it. `metadata: { journal: ["A", "B"] }` used to match only a stored list holding both; write `[["A", "B"]]` for that. An empty Array is refused.
- **Extracted tags are no longer made singular.** The code cut the "s" off words that are not plurals (`arthritis` became `arthriti`). The prompt still asks the model for singular forms, and the `tag_curator` robot merges plurals that slip through. Tags already stored are not changed. Removed: `TagService.singularize_tag_levels`, `.singularize_level`, `.plural_candidate?` and `.proper_plurals`, their word lists, the `content:` argument of `.validate_and_filter_tags`, and the `activesupport` dependency.
- **`ruby_llm` must be below 2.3.** The `claude_code` provider built into ruby_llm 2.3.0 cannot find Claude Code's login on macOS (crmne/ruby_llm#2115), and it takes the place of the one in `ruby_llm-providers-claude_code`. The limit goes once a release has the fix.
- **Benchmark enrichment model.** `--enrichment configured` extracts tags, propositions and entities with `claude_code/claude-haiku-5-5`, set by the harness so a user config file cannot change it, instead of whatever HTM is configured with. `--enrichment-model PROVIDER/MODEL` names another. The embedding is unchanged.
- **Embedding task prefixes** (#152). HTM now tells an embedding model whether it reads a stored memory or a query. The default model, `nomic-embed-text`, gets the `search_document: ` and `search_query: ` prefixes it was trained with. **Upgrading: run `htm db rebuild_embeddings` once if your memories were embedded with nomic.** Vectors made without the prefix are not comparable with new ones; until the rebuild, HTM logs a warning. Setting both prefixes to `""` keeps the old behaviour. Other models and custom `embedding_generator`s are sent what they were before.
- **Tags name what a text is about, not what kind of text it is** (#154). The tag prompt rules out tags such as `communication:conversation:small-talk`, has non-technical example domains, and asks for 0 to 5 tags instead of 2 to 5. A text with no subject ("Hi! How are you?") gets the answer `NONE` and no tags. Existing tags are not changed; a prompt set in your own config file is still used as it is.
- **Duplicated code removed; Exhale reports none.** The examples print with heredocs instead of runs of `puts` (their output is unchanged), `HTM::Models::SoftDeletion` holds the soft delete that five models each had a copy of, and `TagService` and `EmbeddingService` report failures through `CircuitBreaker::Guarded#failing_as`, as `EntityService` does. A failure is now logged as `TagService: Tag extraction failed: ...` and `EmbeddingService: Embedding generation failed: ...`, the text of the error that is raised.
- **The propositions of one memory are embedded with one request** (#156) instead of one each, by the new `GenerateEmbeddingsBatchJob`. A request that fails is repeated one text at a time. An `embedding_generator` of your own is still called once per text unless it has a `batch` method. `proposition.batch_embeddings: false` restores one job per proposition.
- **The benchmark asks each question with `recall(now:)`** (#155) and no longer resolves time phrases itself. `asgard bench run --timeframe auto` lets recall find the phrase in the question's text.
- **The benchmark reads exact nearest neighbours** (#155). PostgreSQL used the approximate HNSW index for some questions and not others, depending on when autovacuum ran, so two runs of the same code could rank questions differently.
- **`entity.types` is empty by default** (#125): the entity types come from the active domain profiles. A configuration that sets it still replaces the types. Read `HTM.config.entity_types` for the effective list, as before.
- **Hybrid recall reranks its results** (#140). `recall(strategy: :hybrid)` now settles near-ties by recency, restatement and confidence, and returns a proposition and the memory it came from as one result. `recall(rerank: false)` or `rerank.enabled: false` gives the previous order.
- **Recall and robot groups send far fewer statements.** `recall` marks the memories it returns in working memory with one `UPDATE` instead of two queries each: a recall of 100 sends 4 statements instead of 106. A robot group flags a shared memory for all its members at once, so syncing 100 memories to a robot takes 2 statements instead of 501 and about 3 ms instead of 55. `assemble_context` no longer reads the embedding and text of every memory to label it: about 20 ms instead of 57 with 1,000 memories. Full-text recall skips its fuzzy matching, which compares every memory, when the word matches already fill the limit; the results are the same.
- **All robots share one memory within a namespace** (#141), no longer always within the database. With nothing configured there is one namespace, `default`, and nothing changes. The unique indexes on content, tags, entity names and file paths include the namespace: SQL of your own with `ON CONFLICT (name)` on `tags`, for example, needs `(namespace, name)`.
- **Hybrid and full-text recall find fuzzy matches through an index** (#182) instead of comparing the query with every memory. With 12,000 synthetic memories hybrid recall went from 427-1,155 ms to 143-200 ms, and full-text recall from 306-1,000 ms to 12-41 ms when it needs fuzzy matches. The same memories are returned; in full-text recall, equal scores now come newest first instead of in no fixed order.
  - Migration `00025` adds the indexes. It takes about half a second and 11 MB for 12,000 memories, blocks writes to `nodes` while it runs, and makes storing a memory about 0.2 ms slower.
  - Memories longer than 2,000 characters do not fit in the index and are still compared one by one. A query that shares no three-letter sequence with most memories takes as long as before.

### Fixed
- **A migration that fails leaves nothing behind** (#191). It and its record in `schema_migrations` are now one transaction. A migration that failed halfway used to leave its tables, and the next run stopped with "already exists".
- **Two processes can migrate one database at the same time** (#191). The second waits for the first and then finds nothing pending; it used to stop with "already exists".
- **Two migration files with the same number raise an error** (#191). The second was reported as already migrated and never ran.
- **`HTM::Database.drop` drops HTM's trigger functions too.** It left them behind, so `htm db reset` stopped with `function "nodes_event_time" already exists`.
- **Cached searches cannot be mixed up by their text** (#193). The cache key joined values with commas, so a filter value with a comma in it could share the key, and the cached result, of another search.
- **A timeframe of two Dates includes its last day** (#193). `Date.new(2024, 1, 1)..Date.new(2024, 12, 31)` ended at midnight at the start of December 31.
- **HTM opens its database only once when threads come together.** Two threads or fibers that needed it at the same moment, such as the first two requests to a web app, could each open a connection pool. The models could then use another one than `HTM.db`, and what they wrote was outside of its transactions.
- **`asgard` works in a clone of this repository alone** (#172). Every command stopped with `undefined local variable or method 'gem_version'` unless the shared `dev` tasks were there too. The tasks they provide, such as `quality`, still need them.
- **The parallel test suite honours `HTM_SERVICE__NAME`.** `asgard test_check` created worker databases under the configured service name, but the workers connected as `htmN`, so with any other service name database tests were skipped or failed. Two worktrees can now run the quality gate at the same time.
- **A test seed can be run twice on one database** (#157). The hybrid search tests create tags the way the library does, so a soft-deleted tag from an earlier run is restored rather than inserted again.
- **An example that cannot use its database now shows the real error**, such as a table missing because migrations have not been applied, and names `asgard examples setup` as the fix. It used to say only that the database was not available.
- **"Nothing to extract" is no longer stored as a proposition** (#153). When a model's reply holds a list, only the list items are kept, so preambles and closing remarks are dropped. Both proposition prompts ask for `NONE` when there are no facts, and a line that reports there was nothing to extract is rejected. The guide shows how to find such propositions stored earlier.
- **A proposition that begins with a decimal number keeps it.** "3.5 million people ..." used to be stored as "5 million people ...", because `3.` was taken for a list number.
- **Documentation checked against the code.** The API pages list every option of `remember`, `recall`, `timeline` and `search_with_relevance`. Provider keys are given as the `HTM_PROVIDERS__*` variables HTM reads, not as plain `OPENAI_API_KEY` and the like. The `:fiber` job backend is described as it works: jobs run in the background only inside an `Async` reactor. Hybrid search is shown with its entity source, the five tables added since 0.1.0 are listed, and sample output, dead links, ADR statuses and the tool count (74) are corrected.
- **Vector searches return as many memories as asked for, and more of the nearest ones.** Three causes, all in the HNSW index, which vector and hybrid recall, near-duplicate detection, relationships and the robot teams use:
  - Deleted and filtered rows were taken out after the index had picked its candidates, so on pgvector before 1.0 a filtered search could return a few rows or none. Every pooled connection now sets `hnsw.iterative_scan = strict_order`.
  - Each recall updated two indexed columns, `access_count` and `last_accessed`, which added a copy of every returned memory to the index. Hundreds of recalls of the same memories between two vacuums hid other memories. Migration `00024` drops those two indexes, which also makes recording a recall much faster.
  - pgvector looks at 40 candidates by default, which missed about one in ten of the nearest memories at 12,000. The new setting `database.hnsw_ef_search` (1 to 1000) defaults to 200.
- **Hybrid search ranks memories at equal distances the same way every time** (#159). When several were equally far from the query at the vector candidate cutoff, which of them were kept depended on the order of the rows in the table, which every recall changes. The newest are now kept.
- **"The last week of August 2023" is no longer read as last week.** Recall (`timeframe: :auto` and timeframe strings) and the event time read from a memory's text or given as `occurred_at:` now resolve the first or last days, weeks, weekends, months, quarters or halves of a named month, quarter or year, and a numbered day, weekday, weekend, month or quarter of it. Where the dates are not clear ("the second week of November", "last week before January 23") `:auto` sets no timeframe, and a timeframe string or `occurred_at:` raises an error instead of using a wrong range. "Last week" and "last week of work" are read as before.
- **A memory from the future no longer outranks one from this moment.** Without `now:`, relevance scoring gave a memory with a future `occurred_at` a recency score above 1, which grew the further ahead it was. Its age now counts as zero. This changes the default ranking of memories of planned events.
- **Storing the same thing from several threads or processes no longer fails.** Remembering the same content, or using the same new tag, at the same moment raised `Sequel::UniqueConstraintViolation` for all but one caller, and creating `HTM` instances with the same new robot name could store that robot several times. Robots duplicated earlier are not merged.
- **A cached search no longer hides what was stored since.** An invalidation now reaches every `HTM` instance in the process, a finished background job invalidates cached searches (a memory stored just before a vector recall could stay unfindable until the cache expired), and a search that was running during an invalidation is not used afterwards. The cache also no longer keeps the keys of entries it has dropped.
- **An error while applying a robot group's change no longer ends the process.** It is logged, and the listener goes on. A listener that loses its connection closes it before opening another.
- **Sidekiq and ActiveJob retry a failed job** (#181). Every job caught its own errors, so a short model outage left memories without embeddings, tags, entities or propositions, and the queue reported the jobs as done. See `docs/guides/adding-memories.md#when-a-job-fails`.
  - A temporary failure (a failed model call, an open circuit breaker, a database that is lost, full or contended) is retried 5 times. The first wait is longer than `circuit_breaker.reset_timeout`, and it doubles each time. A permanent one, an unusable model reply included, is logged and not retried. `HTM::Jobs::Failure` holds the rule.
  - A job's `perform` now raises its error. `remember` still never does, and the `:inline`, `:thread` and `:fiber` backends still log and go on. `htm tags rebuild` now counts the nodes it could not tag.
  - A second run repeats no model call whose answer is known. `metadata.enrichment.tags` and `metadata.enrichment.propositions` record that a node was answered, also when there was nothing to store. The propositions of a memory are stored in one transaction, and a retried batch handles only its unfinished nodes.
  - A failed run of a job is one line in HTM's log, naming the job and the nodes, besides what the model service and its circuit breaker log about the call.
- **A Sidekiq or ActiveJob worker that never created an `HTM` instance can run jobs.** It failed with `uninitialized constant HTM::Models`, because only `HTM.new` or a database call loaded the models.
- **`forget` also forgets the propositions extracted from the memory** (#183). They used to stay recallable, after a soft or a permanent delete, `forget_content` and `forget_entity`. `restore` brings back exactly those that went with the memory. See `docs/guides/propositions.md#forgetting-a-memory`.
  - A proposition stays while another active memory yields it, or when it was also remembered directly. Unloading or re-syncing a file now follows this rule too; it used to delete the propositions of a removed chunk whatever else supported them.
  - A propositions job still running when its memory is forgotten stores nothing more.
  - Propositions leave working memory with their source, also in `unload_file`.
  - Propositions of memories forgotten before this version are not touched. `htm.forget(id, soft: false, confirm: :confirmed)` on such a memory removes them.
- **`forget(id, soft: false)` deletes a memory that is already soft-deleted.** It returned `true` and deleted nothing. Forgetting a soft-deleted memory again no longer raises `Sequel::NoExistingObject`.
- **Full-text and vector search accept a metadata filter whose value contains a question mark.** They raised `Sequel::Error` (mismatched number of placeholders).

### Added
- **Extensions: tables of your own in HTM's database** (#191). `HTM::Database.register_extension :xyzzy, migrations: DIR` lets a gem or an application keep tables named `xyzzy_*` beside HTM's, with foreign keys to `nodes`. `setup` and `migrate` run its migrations after HTM's and record them in `xyzzy_schema_migrations`; `drop`, `info`, `migration_status` and `dump_schema` know its tables. See `docs/guides/extensions.md`.
  - An extension's migration that creates, changes or drops anything outside its prefix is rolled back, and the `HTM::MigrationError` names what it changed.
  - `drop` (so also `htm db reset`) and `dump_schema` refuse when the database has tables of an extension the process has not registered. `drop(unregistered: :drop)` and `dump_schema(unregistered: :leave_out)` go on.
  - `assert("message") { ... }` in any `HTM::Migration` states what must be true before it runs.
  - `HTM::Database.drift` lists how the live schema differs from `db/schema.sql`.
- **Documents stored as several memories are found and counted as one** (#199). `recall`, `count` and `facets` take `distinct: "document_id"`, or any other top-level metadata key. See "Documents Stored in Pieces" in `docs/guides/recalling-memories.md`.
  - `recall` returns the best memory of each document, so `limit` and `offset` page through documents.
  - The total and every facet count are numbers of documents, and `facets(ids: true)` lists the values of the key, best match first.
  - Memories without the key are left out. So are propositions, which do not take over the metadata of their source; the guide to propositions now says so.
- **Recall that can narrow** (#193), for a search page with filters and counts. See `docs/guides/recalling-memories.md`.
  - `recall(tags:, tag_match:)` keeps the memories with a tag or one under it, with every strategy.
  - `recall(nil, tags: ...)`: without a topic, recall lists what the filters keep, latest first, and asks no model.
  - `htm.count` gives the number of matches, and `htm.facets` also counts them by tag, metadata value, entity type, entity and period. They count every match and write nothing. `total_is` and `capped` say which numbers are minimums. On 32,784 memories they took between 11 and 302 ms.
  - `recall(sources:)` chooses the hybrid searches for one call, and `recall(observe: false)` leaves no trace of the recall.
  - `recall(offset:)` gives the next page of a list. The guide says what paging means for vector and hybrid searches.
- **PubMed RSS example.** `asgard examples pubmed` (`examples/14_pubmed_rss/`) remembers the articles of a PubMed search's RSS feed in a database of its own, `htm_pubmed`, and asks memory about them. With MeSH imported, it tags them with the MeSH headings of their PubMed records. It comes with a `pubmed` environment in the bundled defaults and a `qwen` model setup for the examples.
- **PubMed graph example.** `asgard examples pubmed_graph` (`examples/15_pubmed_graph/pubmed_graph.rb`) writes one HTML page that draws everything in `htm_pubmed` as a force-directed graph, with the articles grouped by topic, search, filters and the text of each memory.
- **PubMed Atlas example.** `asgard examples pubmed_atlas` (`examples/15_pubmed_graph/app.rb`) starts a local Sinatra application over `htm_pubmed`: the graph, a knowledge graph of its entities, linked Vega charts, search with HTM's three strategies side by side, robots (robot_lab) that answer questions with citations, and the robot teams' waiting cases as proposals. It has its own `Gemfile`; HTM's dependencies do not change.
- **CI runs the tests and quality gates on every pull request** (#172), and compares recall between two versions on request (Actions, Benchmark). `asgard gates` runs the same gates locally.
- **Example model setups.** `examples/00_common.rb` lets every example run with HTM's configured models (`config`, the default), all-LM Studio models (`lms`) or Claude Code for tags, propositions and entities (`claude_code`), chosen with `--models NAME` or `EXAMPLES_MODELS`. `examples/00_cc_setup.rb` checks that the `claude` CLI is installed and logged in and that each claude_code model answers.
- **Benchmark progress.** A benchmark run prints how many turns and questions are done and about how long the rest takes, at most every 30 seconds, and `run.log` gets one line per stored turn. It used to print nothing while it stored a conversation, which takes hours with real models.
- **`asgard bench run --tier2`** answers with `claude_code/claude-sonnet-5-5` and judges with `claude_code/claude-opus-5-5`; `--answer-model` or `--judge-model` replaces either one.
- **`embedding.document_prefix` and `embedding.query_prefix`** (#152, `HTM_EMBEDDING__DOCUMENT_PREFIX`, `HTM_EMBEDDING__QUERY_PREFIX`) set the prefixes for models such as E5 and BGE. See `docs/guides/configuration.md#task-prefixes`.
  - `HTM.embed` and `HTM::EmbeddingService.generate` take `role:` (`:document` by default, or `:query`), and `HTM.embed_query` is new. An `embedding_service` given to a search is asked for `embed_query` when it has it, else `embed` as before.
  - Each stored embedding records its model and prefix in `metadata.enrichment.embedding`. `HTM::EmbeddingProfile.stale` is the dataset of memories to embed again, and the first vector search of a process logs one warning when it finds any among the oldest.
- **`tag.max_sample_share`** (`HTM_TAG__MAX_SAMPLE_SHARE`, default 0.2, #154). A tag on more than this share of the newest 1,000 memories, and on at least 10 of them, is no longer shown to the model as an existing tag to reuse. `1.0` turns the limit off.
- **Tag spread in the benchmark report** (#154): distinct tags, tag links per node and the share of nodes carrying the most common tag, for one run and side by side for two.
- **`proposition.tag_mode`** (`HTM_PROPOSITION__TAG_MODE`, #156): `each` (default) tags every proposition with its own LLM call, `batch` tags all propositions of a memory with one call, and `inherit` gives them the memory's tags without a call. A batch reply that does not answer for every proposition exactly once is dropped and the propositions are tagged one at a time. See `docs/guides/propositions.md`.
- `HTM::EmbeddingService.generate_batch` (it takes `role:` and sends the task prefixes, as `generate` does) and `HTM::TagService.extract_batch`, and `batches?` on both (#156).
- **Enrichment calls in the benchmark report** (#156): calls, calls per turn and seconds per call for embeddings, tags, propositions and entities, and `--proposition-tags MODE` to compare the tag modes.
- **Relationship walk in hybrid search** (#138, `relationships.recall_enabled`, off by default): a fifth search source that starts from the best vector matches and follows the `node_relationships` edges one hop, in both directions, ranking the memories it reaches by the summed weight of the edges. See `docs/guides/search-strategies.md#the-relationship-walk`.
  - Bounded by `relationships.seed_limit` (5), `relationships.seed_min_similarity` (0.6) and `relationships.max_neighbors_per_seed` (5). It obeys the recall's filters, `search.disabled_sources` (`relationships`) and `explain: true`; raw hybrid rows gain `relationship_rank` and `relationship_weight`.
  - Off because no benchmark run had better overall numbers with it, and most had clearly worse ones (`docs/development/benchmark.md`). `asgard bench run --relationships on` measures it.
- **`recall(now:)`** (#155) asks a question as if it were another moment. Relative time phrases (`timeframe: "last week"`, `:auto`) are measured from it, in its zone; without an explicit timeframe, memories from after it are left out; and `with_relevance` counts a memory's age back from it. It is independent of `as_of:`. Without it nothing changes. See `docs/guides/recalling-memories.md`.
  - `HTM::Timeframe.normalize`, `HTM::TimeframeExtractor.extract` and `.parse` take `now:`; `HTM::SearchFilters.build` takes `now:` and `not_after:`; `HTM::NodeView.recall_options` passes `now`.
- **`asgard bench diff RUN RUN`** (#159) lists the evidence turns that fell out of the first k results, or entered them, from one benchmark run to another, with their ranks and the counts per question kind. It refuses runs over different questions, evidence or data. `--fail-on-worse` exits 1 when any question got worse. See `docs/development/benchmark.md`.
- **Domain profiles** (#125): a YAML file naming the entity types of one field and the predicates that may relate them. See `docs/guides/domains.md` and ADR-022.
  - `domain.profiles` (`HTM_DOMAIN__PROFILES`) lists the active profiles, which are merged; `domain.path` is a directory with your own. The default is the bundled `general` profile, which holds the same five entity types as before, so entity types and prompts are unchanged.
  - `HTM::Domain` answers `entity_types`, `predicates`, `predicate(name)` and `allows?(subject_type, predicate, object_type)`, checks a file with `HTM::Domain.validate(file)` and lists what can be activated with `HTM::Domain.library`. An unknown or invalid profile raises `HTM::DomainError` (an `HTM::ConfigurationError`) when the configuration loads.
  - The entity prompt explains the types of a profile that describes them (`entity.described_types`).
  - `general` also holds ADR-021's ten predicates. Relations are not extracted yet.
- **Importers for published standards** (#128): MeSH, OBO, SKOS (as N-Triples), delimited text, LinkML, schema.org and the UMLS Semantic Network, with the standard library only. See `docs/guides/standards.md`.
  - `HTM::DomainImport.run(:mesh, "desc2026.gz", as: :vocabulary, name: "mesh")` loads a taxonomy into the new `vocabulary_terms` table (**run `htm db migrate`**, migration `00020`). Importing the same file again changes nothing.
  - `HTM::Domain.draft_profile(:linkml, "biolink-model.yaml", name: "biomedical")` returns a published schema as a draft domain profile to cut down by hand.
  - `HTM::Domain.read_standard` returns the records of a file without storing them, and `HTM::Domain.register_importer` adds a format.
- **Reranking of hybrid results** (#140, `recall(rerank:)`, `rerank.*`). See `docs/guides/search-strategies.md#reranking`.
  - Recency, restatement and confidence adjust the fused relevance within one shared bound, `rerank.max_adjustment` (0.1): a memory more than 10% more relevant than another is never overtaken by them.
  - `rerank.diversity` (0, off) marks a memory down for being close to one already chosen.
  - `config.reranker`, unset by default, is a callable that scores the candidates against the query, such as a cross-encoder. If it fails, the fused relevance is used.
  - Raw rows gain `rerank_relevance`, `rerank_factor` and `rerank_score`, and `explain: true` lists the stage. `asgard bench run --rerank off` and `--diversity X` measure it.
- **Tags from a published vocabulary** (#126). `tag.mode` (`HTM_TAG__MODE`) is `free` (the default, unchanged), `controlled` (only terms of the vocabulary the active domain profiles name) or `mixed`. See `docs/guides/tags.md`.
  - PostgreSQL shortlists at most `tag.candidate_limit` (25) terms that a text may be about, and the tag extractor chooses among them. Without a candidate, `controlled` mode makes no LLM call.
  - `tag_vocabulary` in a profile is a name, or a mapping of `name`, `max_depth` and `stop`.
  - One concept is one tag; its memories are also found under the term's other places in the taxonomy.
  - `HTM::Models::Tag.usage` reports how many of the tags in use are on only one memory.
  - The tag curator does not merge two vocabulary tags or retire one.
- **Entity authorities** (#127): mentions can be looked up in a published list of real things, such as HGNC for genes. See `docs/guides/entities.md`.
  - `HTM::DomainImport.run(:tsv, file, as: :authority, name: "hgnc", ...)` loads one into `authority_records` (**run `htm db migrate`**, migration `00021`), and a domain profile lists it under `authorities`.
  - The resolver asks it after exact names and aliases and before fuzzy matching. The entity gets the approved name, the identifier and the unambiguous synonyms, so `HMG14` and `HMGN1` are one entity and `GATA1` and `GATA2` stay two.
  - `htm.entity("HGNC:4984")` and `recall(entity: "HGNC:4984")` find an entity by its identifier.
  - The entity curator merges entities with one identifier without an LLM call and never pairs entities with different identifiers of one authority.
- **Document annotations** (#129): files that arrive with subject headings or annotated entities need no LLM call for them. Off until a domain profile asks for it. See `docs/guides/annotations.md`.
  - A profile's `frontmatter` turns keys into tags of an imported vocabulary or into entities.
  - `annotator: pubtator` looks a paper up by the PMID or PMCID in its frontmatter, once per file (**run `htm db migrate`**, migration `00022`). Only that identifier is sent. An unknown paper or a failed request falls back to the extractor.
  - `HTM::Annotators.register` adds another service.
  - The jobs of a new file chunk are queued after the chunk is linked to its file; until now a job could run before that. `remember` yields the node id at that point.
- **`biomedical` domain profile** (#130): nine entity types and ten predicates from the Biolink Model, with MeSH tags and the MeSH, HGNC and Gene Ontology authorities once they are imported. See `docs/guides/biomedical.md`.
  - The `pubtator` profile, active only when named, turns on the PubTator lookup and nothing else.
  - `bench/bin/domain` loads files under one configuration and reports tags, entities, possible relations and extractor calls.
- **Namespaces** (#141, **run `htm db migrate`**, migration `00023`): `HTM.new(namespace: "customer-42")` keeps the memories, tags, entities, profiles, files, robots and recall log of one customer apart from all others in the same database. See `docs/guides/namespaces.md` and ADR-023.
  - `namespace` (`HTM_NAMESPACE`, `default`) is used when `HTM.new` is given none; existing rows are in `default`.
  - `recall(namespace:)` reads another namespace, several, or `:all`. No other call does, and ids of another namespace are refused.
  - `purge_deleted` deletes the forgotten memories of one namespace. `HTM.namespaces` lists them all.
  - `HTM.with_namespace(name) { ... }` sets it for code that uses the models or the robot teams; `HTM.namespaces` counts the memories of each. `HTM::RobotGroup.new` and Sinatra's `init_htm` take `namespace:`.
- **Sessions** (#141): `HTM.new(session:)` or `remember(session:)` records the conversation a memory comes from, `recall(session:)` searches one or several, and `htm.session_nodes(id)` returns its memories in order.
- **A domain per namespace** (#194, **run `htm db migrate`**, migration `00028`): `HTM::Domain.assign("down-syndrome", %w[biomedical])` gives one namespace its own domain profiles, so a biomedical and a general collection can share a database and a process. See `docs/guides/domains.md#a-domain-for-each-namespace`.
  - Entity types, tag vocabulary, authorities, front matter rules and annotators follow the namespace, in background jobs too. `HTM::Domain.for(name)`, `.assigned`, `.unassign(name)` and `domain.namespaces` in the configuration go with it. A namespace without its own domain uses `domain.profiles`, as before.
  - `HTM::Domain.assign` returns what the namespace holds from under another domain (`HTM::Domain.drift(name)` at any time). Nothing stored is changed.
  - The stamps `metadata.enrichment.tags` and `.entities` are now `{ "at": time, "domain": [profiles] }` instead of a time alone. `HTM::EnrichmentStamp.under_other_domain(kind)` finds memories read under other profiles.
  - **Deprecated:** `HTM.config.active_domain`. It still works, and like its replacement `HTM::Domain.active` it answers for the current namespace.
  - With `tag.mode` `controlled` or `mixed`, a namespace whose domain has no vocabulary is tagged as in `free`.

## [0.3.0] - 2026-12-15

What HTM stores and how it recalls it are both easier to see and to control. A write gate keeps noise and secrets out of memory, restatements are counted and near duplicates can be merged when they are written, propositions are extracted with their context and speaker, and an entity can have a short profile that heads every context. `recall(explain: true)` shows why each result came back, an optional recall log keeps what was asked, and hybrid search weighs rare entities above common ones. A recall benchmark on LoCoMo measures the result. The two gems release together: htm-cli 0.3.x runs against htm 0.3.x, and it has the commands and MCP tools for all of this.

### Upgrading from 0.2.0
- **Run `htm db migrate`.** Migration `00017` creates the `recall_logs` table. The table stays empty unless `recall_log.enabled` is set.
- **Migration `00018` adds `nodes.restated_count`** and backfills it from `robot_nodes.remember_count` (#135).
- **Migration `00019` creates `profile_entries`** and the `profile_entries_node_purged` trigger (#142).
- **Custom relevance weights must now include `relevance.restated_weight`** in the sum of 1.0 (#135). The defaults move `access_weight` from 0.1 to 0.05 and give `restated_weight` 0.05.

### Added
- **Proposition extraction is given context** (#134). See `docs/guides/propositions.md`.
  - The proposition prompt has four new placeholders: `%{preceding_context}` (the previous chunk of the same file, for resolving references only), `%{observed_on}` (the node's `occurred_at`), `%{speaker}` (the node's `metadata.speaker`) and `%{existing}` (the nearest stored propositions, for avoiding duplicates only). `HTM::PropositionContext` builds them.
  - New prompt rules: relative time phrases become absolute dates counted from `%{observed_on}`, one date per proposition, a change is kept as one proposition, the speaker of a conversation is named, and what a document says is extracted rather than the fact that it was shared.
  - The speaker is stored as `metadata.speaker` of the proposition node, so `recall(..., metadata: { speaker: "user" })` filters on it. The extractor marks it with `[speaker: NAME]`; a proposition without a marker takes its source node's `metadata.speaker`.
  - New settings: `proposition.context_limit` (1000 characters; `0` gives no preceding context) and `proposition.existing_limit` (0, off: above 0, each extraction costs one vector query).
  - `HTM.extract_propositions` and `HTM::PropositionService.extract` take the context (`preceding_context:`, `observed_on:`, `speaker:`, `existing:`); `HTM::PropositionService.extract_attributed` returns each proposition with its speaker.
  - Preceding context is found for file chunks only. There are no sessions yet, so the turns before a remembered conversation turn are not looked up; pass them to `HTM.extract_propositions`.
- **Write gate** (#143): a deterministic check (patterns and arithmetic, no LLM call) that keeps noise and secrets out of memory. See `docs/guides/write-gate.md`.
  - `HTM::WriteGate.assess(content)` returns a noise score from 0 to 1, the reasons and the labels of any secrets. Signals: terminal and package-manager output, stack traces, trivial acknowledgements, long dumps. The score is the highest signal, not the sum; a keep-word ("decision", "prefer", "convention", "always", "never") caps it; a secret overrides the cap.
  - Secrets are found by specific shapes only: AWS, GitHub, GitLab, OpenAI, Anthropic, Slack, Stripe, Google, HuggingFace, npm and SendGrid keys, JWTs, private key blocks, and connection strings with a password (`HTM::WriteGate::Secrets::LABELS`). The secret itself is never written to a log line, an error, a reason or metadata: only its label.
  - `write_gate.mode`: `off` (default; nothing is examined), `warn` (store, log, stamp `metadata.write_gate`) or `strict` (raise `HTM::RejectedError`, an `HTM::ValidationError`, before anything is stored, sent to a provider or enqueued). Also `write_gate.noise_threshold` (0.7), `write_gate.ignore_patterns` and `write_gate.check_files`.
  - `remember(gate:)` narrows one call to `:secrets` or `:none`.
  - Loaded files never go through the noise signals. With the gate on they are checked for secrets: `strict` refuses the whole file before any chunk is stored (`write_gate.check_files: false` turns this off).
- **Restated count** (#135): `nodes.restated_count` (migration `00018`, default 1) counts how often a memory was stated. Remembering the same content again adds one (also when it restores a forgotten node); the propositions job adds one when another source yields a proposition already stored, and links the proposition `derived_from` that source too, so a re-run counts nothing (file chunks and their propositions are left out); a merge adds the dropped node's count. Existing nodes are backfilled with the sum of their robots' `remember_count`, which already holds the exact repeats and the counts the consolidator folded together. Rows of every search, `NodeView` and the robots' node briefs (`said Nx`) carry it. See `docs/guides/adding-memories.md#restatements-and-near-duplicates`.
- **Write-time near-duplicate merge** (#135, `dedup.enabled`, off by default): when a node's embedding is stored, `HTM::NearDuplicate` merges it with its nearest neighbor at or below `dedup.max_distance` (cosine, 0.05, not yet measured) without an LLM call. The richer text survives; the other is soft-deleted and linked `merged_into` it with `process: 'dedup'`. Chunks, propositions of chunks, sibling propositions, pairs known different ways or with a `valid_until`, pairs whose entities disagree and pairs whose texts differ in numbers, negation or weekday and month names are left alone. With entity extraction on, the merge waits until both nodes' entities are known. `HTM::NodeMerge` holds the fold it shares with the consolidator's `merge_nodes`.
- New settings: `relevance.restated_weight` (0.05), `robots.archivist.max_restated_count` (1), `dedup.enabled` (false), `dedup.max_distance` (0.05, must be between 0 and 1).
- **Hygiene audit** (#143): `htm.hygiene_audit` lists the stored nodes the gate objects to, read-only and in batches; `htm.hygiene_clean(candidates, confirm: :confirmed)` soft-deletes the noise (a dry run without the confirmation; `restore` undoes it) and never removes a node that holds a secret.
- **`recall(explain: true)` shows which search found each result** (#137). Each result gains an `explain` hash: its rank and raw score in each search that found it (`searches`), what each search added to the RRF score (`rrf_term`), the fused `rrf_score`, and `adjustments` for stages that score the results again after the search. See `docs/guides/recalling-memories.md`.
  - Works with every strategy. `:vector` and `:fulltext` give the same hash with their one search and no RRF score; `with_relevance: true` records its relevance score as an adjustment.
  - `explain: true` returns full node hashes, as `raw: true` does. Without it, results are exactly as before and no extra work is done.
  - The hybrid entries are built from `HybridSearch::RrfSql::SOURCES`, so a new search source is explained without a change to the explain code.
  - `LongTermMemory#search`, `#search_fulltext`, `#search_hybrid` and `#search_with_relevance` take `explain:`; `HTM::NodeView.recall_options` passes it and `recall_entry` carries the hash through.
- **An optional recall log** (#137), off by default (`recall_log.enabled`, `HTM_RECALL_LOG__ENABLED`). Each `recall` writes one `recall_logs` row: the query, the options that were set, the robot, the strategy, and the returned node ids with their scores. No memory content is copied.
  - `HTM::RecallLog.recent` lists the latest recalls and `HTM::RecallLog.for_node(node_id)` the recalls that returned a node, with its rank and score in each; `HTM::NodeView.recall_log_entries` gives them with ISO8601 times.
  - Retention by count and by age: `recall_log.max_rows` (10000) and `recall_log.max_age_days` (90), each turned off with `0`, applied once every `recall_log.prune_every` (100) logged recalls.
  - With the setting off, `recall` makes no write and no extra query. A log write that fails is logged as a warning and never fails the recall.
- `HTM::InputValidator.boolean!`.
- **Entity profiles** (#142): a short, capped list of durable statements kept about one entity (most often the user) and placed ahead of recalled memories in a context, so a robot has it on every turn. See `docs/guides/profiles.md`.
  - `htm.profile(entity, removed:)`, `profile_add(entity, kind:, content:, sources:)`, `profile_edit`, `profile_remove` (a soft delete), `profile_restore` and `profile_context(entity, max_tokens:)`. An entity is named by its name, an alias, its id or its record. One profile per entity, shared by every robot; each entry records its sources (node ids) and the robot that wrote it.
  - Kinds: `identity`, `instruction`, `relationship`, `attribute`, listed in that order. Every write goes through `HTM::Profile::Writer` and is checked by `HTM::Profile::Rules`; a write that breaks a rule raises `HTM::ProfileError` (an `HTM::ValidationError`) with a message saying what the limit is and a `reason`: unknown kind, empty or too long content, full profile (nothing is evicted to make room), duplicate, unknown source, or an instruction that cites no active memory.
  - `WorkingMemory#assemble_context(profile:)` puts the profile first. It is not part of working memory and is never evicted, but it counts against `max_tokens`; a profile too long for the budget is cut by whole entries, a warning is logged and no memories are added. Without `profile:` the context is unchanged.
  - An entry whose sources are all forgotten is left out of contexts until one is restored. A merge rewrites no entry: the target lists its own entries first, and those past `profile.max_entries` are left out until some are removed; `unmerge_entity` gives the entries back. `forget_entity` soft-deletes the profile, `delete_entity` is refused while the entity has one, and a purged memory leaves every entry that cited it (an entry left with no source goes too).
  - New settings: `profile.max_entries` (40) and `profile.max_entry_length` (200 characters).
  - Migration `00019` creates `profile_entries` and the `profile_entries_node_purged` trigger. Run `htm db migrate`.
- **A sixth robot team, `profile_keeper`** (#142), in the default `robots.teams`. It reads each new stated or extracted memory that mentions an entity with a profile and makes one change, or none, with `add_profile_entry`, `edit_profile_entry` or `remove_profile_entry`. Its tools act only on the case's entity, and the memory becomes a source of what they write, so it cannot record an instruction without the memory that gives it. It never starts a profile. The command line and MCP tools for profiles belong to htm-cli and are not there yet.
- **Recall benchmark** (#139), for developing HTM: `bench/` and `asgard bench setup|fetch|run|report|check`, against its own `htm_bench` database. It is not in the gem. See `docs/development/benchmark.md`.
  - Tier 1 needs no model and costs nothing: a hash-based lexical embedding and deterministic tags and entities from the corpus's own lists, so two runs give the same numbers. It reports recall@1/3/5/10, MRR, which search sources found the evidence, latency and tokens returned, overall, per question kind and per conversation.
  - The corpus is LoCoMo (ten long conversations, about 2000 questions). It is never in the repository: `asgard bench fetch` (and a run, when it is missing) downloads it from a pinned commit to the git-ignored `bench/data/` (or `HTM_BENCH_DATA_DIR`), checks its SHA-256 and prints its licence. LoCoMo is CC BY-NC 4.0: non-commercial use only. The conversations run one at a time (`--conversations` picks some) and their results are pooled.
  - `bench/thresholds.json`, the floor `asgard bench check` holds a run to, overall, per kind and per conversation. The regression test checks one conversation and is skipped when LoCoMo has not been downloaded.
  - Switches for one-source ablations (`--without-source`), propositions, entities, the configured embedding and enrichment models, and tier 2 (`--answer-model`, `--judge-model`: a model answers from what recall returned and another grades it).
  - Each report says what ingest stored and how long ingest and the questions took. `asgard bench pool` pools runs of different conversations into one result, so a long run with real models can be made one conversation at a time.
- **`search.disabled_sources`** (`HTM_SEARCH__DISABLED_SOURCES`): the hybrid search sources (`fulltext`, `tags`, `vector`, `entities`) left out of the fusion. Empty by default. It exists for measuring what one source contributes.
- **A `bench` environment** in `lib/htm/config/defaults.yml` (database `htm_bench`) for the benchmark: inline jobs, warnings only, no telemetry.

### Changed
- **Access is counted for what a search returns** (#135). Every public search (`search`, `search_fulltext`, `search_hybrid`, `search_with_relevance`, `search_by_tags`) records one access for each row it returns, also when the result comes from the query cache; before, a cached result counted nothing and some searches counted their wider candidate set. Recording an access, and `update_last_accessed`, no longer touch `updated_at`, which the robot teams read as "the content changed".
- **Relevance weights** (#135): `relevance.access_weight` goes from 0.1 to 0.05 and the new `relevance.restated_weight` takes the other 0.05 (`log(restated_count) / log(32)`, capped at 1). A config that sets the four old weights to sum to 1.0 must now include `restated_weight` in the sum.
- **The archivist leaves alone a memory stated more than once** (`robots.archivist.max_restated_count`, #135).
- **`HTM::Robots::EntityAgreement` is now `HTM::EntityAgreement`**, and the consolidator's merge code moved to `HTM::NodeMerge` (#135); the robot action `merge_nodes` behaves as before.
- **A custom `config.proposition_extractor` may take the context as a second argument.** One that takes only the text is called as before, and a custom prompt with only `%{text}` keeps working.
- **`GeneratePropositionsJob` calls `HTM::PropositionService.extract_attributed`**, not `extract`. A test that stubs `extract` to drive the job must stub `extract_attributed`.
- **Hybrid search weighs the entities a query names by how rare they are** (#136). The entity source ranked a memory by how many of the named entities it mentions, so an entity mentioned in most of memory counted as much as one mentioned in six memories, and its memories filled the source's candidate list. Each named entity now weighs `ln(1 + active memories / memories mentioning it)`, a memory is ranked by the sum of the weights of the ones it mentions, and memories with the same sum still share a rank. The counts are the `mention_count` that `htm.entities` reports (merged entities count as one, forgotten memories are not counted), and they are read inside the one search statement. `entity_rank` and `entity_matches` keep their meaning. Set `entity.rarity_weighting: false` (`HTM_ENTITY__RARITY_WEIGHTING=false`) for the old ranking. See `docs/guides/entities.md`.
- **Hybrid search ranks equal scores the same way every time.** Within the fulltext, tag and vector sources, memories with the same score now take their ranks newest first, as the final ordering already did, and the fulltext candidate list breaks ties the same way. Before, the order of ties depended on the query plan, so the same search over the same memories could rank differently once PostgreSQL had refreshed its table statistics. The entity source still gives memories with the same score the same rank.

## [0.2.0] - 2026-12-06

HTM can now record who and what each memory is about (named entity recognition), and the `htm` command line and MCP server have left this gem for one of their own, [htm-cli](https://github.com/MadBomber/htm-cli). This gem is now the library alone. Tags and relationship edges also changed. The two gems release together: htm-cli 0.2.x runs against htm 0.2.x.

### Upgrading from 0.1.1
- **Install htm-cli for the `htm` command and the MCP server**: `gem install htm-cli`. With an older htm installed the `htm` command keeps running that version until htm-cli replaces it: `gem install htm-cli --force`, then `gem cleanup htm`. `htm version` then prints `htm-cli X (htm Y)`. MCP client configs do not change (`"command": "htm", "args": ["mcp"]`).
- **Code that uses `HTM::CLI`, `HTM::MCP` or `HTM::Admin`** needs the htm-cli gem.
- **Run `htm db migrate`, then `htm db rebuild_relationships`.** Migration `00015` creates the entity tables; `00016` deletes the implied tag links and the tag-based edges.
- **Entity extraction is off by default.** Turn it on with `entity.enabled` (`HTM_ENTITY__ENABLED=true`); it costs one more LLM call per new memory.

### Added
- **Named entity recognition** (#121, ADR-020). See `docs/guides/entities.md` and `examples/13_entities_demo.rb`.
  - People, organizations, locations, products, events and custom types (`entity.custom_types`) are stored in `entities`, `entity_aliases` and `node_entities` (each mention with its text, offsets and confidence).
  - `GenerateEntitiesJob` extracts them through `HTM::EntityService`; provider and model default to the tag settings, and `config.entity_extractor` replaces the LLM. Pronouns, bare generic references ("the company") and names not in the text are dropped.
  - A name resolves to a known entity by exact name, merged name or alias, and optionally by pg_trgm similarity (`entity.resolution: fuzzy`) or an LLM disambiguator (`auto`). An ambiguous name becomes a new entity, never a silent merge.
  - `recall` takes `entity:`, `entities:`, `entity_match:` and `entity_type:` with every strategy, and hybrid search gains a fourth source: memories mentioning the entities the query names.
  - New methods: `entities`, `entity`, `entity_nodes`, `related_entities`, `add_entity`, `remove_entity`, `merge_entities`, `unmerge_entity`, `alias_entity`, `entity_report`, `forget_entity` and `delete_entity`. `remember(entities:)` links names by hand, with extraction on or off.
  - Merges are reversible: `unmerge_entity` is a full undo. Entities of different types are never merged (`HTM::EntityError`).
  - `timeline(entity:)` returns an entity's history, and `first_mention` answers from the entity index.
  - A fifth robot team, `entity_curator`, merges duplicate entities.
  - Propositions inherit their source's entities with no LLM call, and a loaded file's frontmatter authors become person entities (`entity.frontmatter_people`).
  - Telemetry: `htm.entity.latency` and `htm.jobs{job: "entities"}`.
- **Relationship edges can be rebuilt without LLM calls**: `htm db rebuild_relationships` computes them again from the stored embeddings and entity mentions.
- **`Archspec.rb`** states the library's layers and what each may use, and the ArchSpec gate of `asgard quality` checks it.

### Changed
- **Nodes carry only their most specific tags.** A node tagged `medicine:genetics:trisomy` is no longer also linked to `medicine` and `medicine:genetics`. A higher level still finds what is under it, because tag searches match by prefix. Tag counts now count the memories that carry a tag, not those under it. `Tag.find_or_create_with_ancestors` is removed; use `HTM::Models::NodeTag.link_names`.
- **Relationship edges come from embeddings and entities, not from tags.** `GenerateRelationshipsJob` links a node to its nearest neighbors by embedding (`relationships.max_neighbors`, `relationships.min_similarity`) and to the memories that mention the same entities.
- **Entity names fold hyphen variants**, so "scRNA-seq" written with a non-breaking hyphen is the same entity.
- **Stricter command line** (now in htm-cli): an option a command does not have is an error, `htm forget` takes one selector, the `htm enrich` commands exit 1 when every node they tried failed, and configuration errors are one line with no backtrace.

### Removed
- **The `htm` command line and the MCP server**, now the [htm-cli](https://github.com/MadBomber/htm-cli) gem: `HTM::CLI`, `HTM::MCP`, `HTM::Admin`, `bin/htm` and their tests. The htm gem no longer depends on `thor`, `fast-mcp` or `ruby-progressbar`.
  - Their documentation moved with them, to the [htm-cli site](https://madbomber.github.io/htm-cli/).
  - The repository's own tasks take the command from htm-cli, a development dependency.
- **The documentation generators are no longer in the gem.** `HTM::Database.generate_docs` is removed, and `HTM::DatabaseDocs` and `HTM::Admin::YardDocs` (now `HTM::YardDocs`) are task files at the repository root (`database_docs.loki`, `yard_docs.loki`) behind `asgard doc db` and `asgard doc yard`. They build htm's own documentation and need pgdd, ActiveRecord and YARD, which are development dependencies.
- **Three sets of examples moved out**: the Sinatra and Rails applications to the htm-demo-sinatra and htm-demo-rails repositories, and the entity shell scripts (`examples/ner_cli_script_examples`) to htm-cli's `examples/`.

### Fixed
- **Entity extraction skipped new names once some entities were known**: the model read the list of known entities in the prompt as the list to look for.
- **A curator robot could keep calling tools after deciding**, and one failing case lost the whole batch.
- `HTM::Models::Tag.popular_tags` raised `PG::AmbiguousColumn`.
- The development console's helpers were written for ActiveRecord and failed under Sequel. They are now `ConsoleHelpers` (`bin/console_helpers.rb`), and `bin/console` starts the console from any directory.

## [0.1.1] - 2026-12-05

Fixes found by reviewing the documentation against the code and by running every example.

### Added
- `examples/00_lms_setup.rb`: starts the LM Studio server, downloads the models HTM is configured to use and loads them all, so concurrent background jobs no longer unload each other's model. The setup docs no longer call `lms load` optional.

### Removed
- **`LongTermMemory#ontology_structure`**, which queried an `ontology_structure` view no migration creates and so always raised. `htm db drop` no longer drops that view, `topic_relationships` view or `extract_ontology_topics()`, none of which exist. Use `htm tags tree` (`HTM::Models::Tag.tree_string`) for the hierarchy.

### Changed
- **The CLI and MCP read a timeframe date as `HTM#recall` does.** A lone ISO8601 date (`htm recall -t 2026-03-01`, MCP `timeframe: "2026-03-01"`) meant "from then until now" there but that whole day in Ruby; it is now that whole day everywhere, and `START..END` includes the whole END day (it used to stop at midnight starting it). Every interface hands the text to `HTM::Timeframe`. For "since a date" use a range ending today, or "since monday".
- **Every config file reads a `defaults:` section.** The XDG file (`~/.config/htm/htm.yml`) and the project file (`./config/htm.yml`, `HTM_CONF`) ignored one, though the bundled defaults, `--config` files and `htm config`'s output use that layout. Each file now applies `defaults:` with the current environment's section merged over it; a file with neither is flat settings, and a file with sections only for other environments applies nothing (before, the XDG file leaked their keys). `HTM::Config.file_settings` holds the rule.
- **ParadeDB's `pg_search` is no longer required.** Migration 00001 created it, but nothing in HTM used it, and `htm db setup` failed on any server without ParadeDB. HTM now needs only pgvector and pg_trgm. Databases that already have it keep it; `DROP EXTENSION pg_search; DROP SCHEMA paradedb;` removes it.
- **Timeframe strings HTM does not recognize raise `HTM::ValidationError`** instead of silently applying no time filter. A blank string still means no filter, and `timeframe: :auto` on a query with no time phrase still searches all time.
- **More timeframe phrasings**:
  - `"last 30 days"`, `"past 24 hours"`, `"last two weeks"` and `"last few days"` work without "in the".
  - `"past week"`, `"past month"`, `"last hour"` and `"last day"` are rolling windows ending now. `"last week"` and `"last month"` stay calendar periods.
  - ISO8601 dates (`"2026-03-01"`, that day) and ranges (`"2026-03-01..2026-03-31"`) are accepted, as is any whole phrase Chronic reads ("March 3, 2025").
- **`"N units ago"` covers the whole unit** (`"3 days ago"` is that day, `"an hour ago"` that clock hour, `"2 weeks ago"` that week from `week_start`, `"a month ago"` that calendar month). It was a one-second window. `HTM::TimeframeExtractor::UnitSpan` does the arithmetic.
- **The database naming rule is enforced before every connection.** `{service_name}_{environment}` was documented as enforced, but `validate_database_name!` was never called, so a name set for one environment served all of them: with `database.name: htm_development` in `~/.config/htm/htm.yml`, `HTM_ENV=test` connected to `htm_development`. `HTM.config.database_config` and `HTM::Database` methods given a URL now raise `HTM::ConfigurationError` for another environment's database. `validate_database_name!` takes an optional name to check.

### Fixed
- **Examples, checked by running each one.** 06's asgard tasks and 10's demo crashed at start-up since `examples_helper` began loading the repo bundle (gems already loaded outside it); 06 now runs each task as its own process against htm_examples (its `bootstrap`/`dev_reset` used to act on the database your shell names), and 10 has its own Gemfile. 10 also crashed on `RubyLLM.logger=` (gone in RubyLLM 2.x) and its dashboard's latency panels queried metric names without `_milliseconds` and its panels named a data source uid (`prometheus`) Grafana does not create; the JSON now declares `DS_PROMETHEUS`, so Grafana's import asks which Prometheus to use. 07 and 12 chat with the configured tag model instead of a hard-coded `google/gemma-3-4b`; 09 gives the model HTM's startup prompt and today's date; 11's multi-process demo now stops its workers (a sleeping process-waiter thread looked dead). 02's `custom_config.yml` and README, 03, 05, 12's README and the helper's comments no longer describe what HTM refuses or no longer does.
- **Timeframes from Chronic included the next period's first second.** "yesterday", "last month" and the like ended at the next midnight, and searches include a range's end, so a memory dated that midnight (every date-only inferred time is one) matched both: "last Tuesday" (Dec 1 00:00) counted as last month. Those ranges now end a second earlier (23:59:59), like Dates and weekends. An exclusive Range (`a...b`) now excludes `b`; the SQL used to include it.
- **`htm enrich process_propositions` and `htm db rebuild_propositions` failed on a proposition already stored.** They stored every extracted proposition without the background job's duplicate check, so one already stored raised "content_hash is already taken", dropped the rest of that node's propositions and left the node to fail again on every run. Both now go through `GeneratePropositionsJob.store_proposition`, which skips stored text and revives a proposition deleted with its old chunk.
- **The XDG and project config files were credited to the bundled defaults, and a flat `HTM_CONF` file was ignored.** `to_source_trace` (example 02) showed `~/.config/htm/htm.yml` values as `bundled_defaults`; a project or `HTM_CONF` file without a `defaults:` or environment section (example 02's `custom_config.yml`) applied nothing. HTM now reads both files itself, records each as its source, and reads them the same way (also `config/htm.local.yml` when anyway_config's `use_local_files` is on).
- **MCP robots guessed dates.** The `remember` tool and the startup prompt now say to leave `occurred_at` out when the text says when it happened ("last Friday"), since HTM dates that against today; a model that set it itself guessed a date in the wrong year. They also say tags are lowercase.
- **`restore` of a node that isn't deleted raised a plain `ArgumentError`**, which code rescuing `HTM::Error` missed and which contradicted its documentation. It raises `HTM::ValidationError`.
- **Weekend phrases on a weekend.** On a Saturday or Sunday "this weekend" resolved to the previous weekend and "last weekend" / "one weekend ago" to the weekend in progress. `HTM::TimeframeExtractor::Weekend` now resolves them all: "this weekend" is the one in progress (on a weekday, the one just ended), "last weekend" and "N weekends ago" count back from the latest weekend that has ended. Weekends end Sunday 23:59:59 instead of including Monday 00:00.
- **The `:active_job` and `:sidekiq` job backends could not run a job.** Each HTM job was wrapped in an anonymous class, but both frameworks store a job's class name and look the constant up when it runs, so every job failed (`ActiveJob::UnknownJobClassError`), and the Railtie picks `:active_job` in every non-test Rails app. Jobs now go through two named, autoloaded classes, `HTM::Jobs::ActiveJobRunner` and `HTM::Jobs::SidekiqRunner` (queue `htm`), carrying the HTM job's class name and String-keyed arguments; `HTM::Jobs::Runner` runs them and accepts only classes under `HTM::Jobs`. `activejob` joins the test bundle.
- **Loaded files got no propositions.** Since epistemic status (#112) the proposition job skipped every `extracted` node, file chunks included, while `htm db rebuild_propositions` still extracted from chunks. The job now skips only the propositions it made (a `derived_from` link with `process: 'proposition_job'`), so `load_file` chunks get propositions again.
- **Fresh installs got the wrong column types.** The Sequel migrations created `integer` ids and `timestamp without time zone` for `created_at`, `updated_at`, `deleted_at`, `last_accessed` and the other bookkeeping times, while databases built under ActiveRecord had `bigint` and `timestamptz`. On a naive column PostgreSQL ignores the offset of a compared time, so a `time_axis: :recorded` filter with a UTC bound was off by the server's UTC offset. Migrations 00002–00008 now create `bigint` keys and `timestamptz`, matching 00013; `db/schema.sql` is regenerated from them. Recreate databases built by the old migrations (`htm db reset`) or convert them with `ALTER TABLE … ALTER COLUMN … TYPE timestamptz` / `bigint`.
- **`db/schema.sql` changed on every dump.** `htm db schema_dump` kept pg_dump's trailing `\unrestrict <random token>` line; it is now dropped with the leading `\restrict`. `htm db load_schema` runs psql with `ON_ERROR_STOP=1`, so a failing statement fails the command instead of reporting success.
- **The invalid-environment error gave advice that doesn't work.** It said to add a section for the environment "to your config", but only the sections of HTM's bundled `defaults.yml` count. It now says to set `HTM_ENV` to one of the listed environments.
- **Hybrid search's tag candidates.** The tag CTE cut to `candidate_limit` with no `ORDER BY`, so with many tagged nodes it could drop the ones matching the most query tags, and it counted node-tag links and tags that `merge_tags` had soft-deleted. It now orders by tag matches and skips retired links and tags.
- **Numeric settings from environment variables stayed Strings.** Only the database integers and two booleans were coerced, so `HTM_PROPOSITION__MIN_WORDS=3` made every proposition check raise `ArgumentError` (Integer compared with String), and the same held for chunking, timeouts, tag depth, circuit breaker, relevance and robot settings. Every nested setting whose bundled default is an Integer, Float or boolean is now converted to that type at load (`HTM::Config::Coercion::TypedSetting`), and a value that isn't one raises `HTM::ConfigurationError` naming the variable.
- **`HTM_ENV` was ignored inside Rails.** anyway_config's current environment (`Rails.env`) came first; `HTM_ENV` now does, as documented. The Rails example app sets `HTM_ENV=examples`.
- **Working memory evicted its most-used, most recent nodes first.** The eviction rank sorted the wrong way; the least-used, least recently used node now goes first.
- `"a"`/`"an"` counted as zero in timeframes ("an hour ago" meant this hour).

## [0.1.0] - 2026-12-05

Memories now record when things happened, how they changed and how they are known. This release also changes the storage format, the default LLM provider and the command line, and renames or removes several APIs. It does not keep backward compatibility.

### Upgrading from 0.0.32
- **Ruby 4.0 or later** is required.
- **Run `htm db migrate`.** Migrations 00010–00014 convert embeddings to `sparsevec`, strip YAML frontmatter from file chunks, add event time, create `node_links` and add epistemic status. Then run `htm enrich process_embeddings` and `htm enrich process_tags` to re-enrich the chunks migration 00011 repaired.
- **Embedding models over 1,000 dimensions are rejected** (for example OpenAI `text-embedding-3-small`), because the `sparsevec` HNSW index allows at most 1,000 non-zero values. The default model is LM Studio's 768-dimension `text-embedding-nomic-embed-text-v1.5`.
- **Ollama is no longer supported.** LM Studio (`:lms`) is the default provider; set `providers.lms.url` (default `http://localhost:1234/v1`) instead of `providers.ollama.url`.
- **MCP client configs** change from `"command": "htm_mcp"` to `"command": "htm", "args": ["mcp"]`.
- **Re-chunk loaded files** with `htm files load_dir DIR --force` to get the new sentence-boundary chunks.

### Added
- **Bitemporal event time** (#110, ADR-017). Nodes record `occurred_at`/`occurred_until` (when it happened), `valid_from`/`valid_until` (when it was true) and `time_source` (`recorded`, `stated`, `inferred`, `derived`, `frontmatter`, `file`).
  - `remember` takes the times, or infers them from the text ("yesterday", "March 3, 2025"; `HTM_EVENT_TIME__INFER`).
  - `recall(timeframe:)` now matches event spans. `time_axis: :recorded` filters on `created_at` instead, and `as_of:` returns what was valid at a moment.
  - Propositions, merges, digests and file chunks derive their event time.
  - `HTM::EventTime` and `HTM::SearchFilters` are new.
  - See `docs/guides/event-time.md`.
- **Memory timelines** (#111, ADR-018).
  - The new `node_links` table records `supersedes`, `merged_into`, `archived_into` and `derived_from` links, each with a reason, transition (`removed`, `restored`, `changed`) and robot.
  - `remember(supersedes:, reason:, transition:)` retires the old state in the same transaction.
  - `htm.timeline(id_or_query)` and `recall(include_history: true)` show how a memory changed.
  - `content_hash` is unique only among active nodes, so a retired state is never revived.
- **Epistemic status** (#112, ADR-019).
  - Nodes carry `epistemic_status` (`asserted`, `extracted`, `inferred`, `hypothesis`) and `confidence`. Evidence is recorded as `derived_from` links.
  - New methods: `remember(status:, confidence:, evidence:)`, `recall(status:, min_confidence:)`, `confirm` and `first_mention`.
  - Working memory labels each memory with its status, and the robot teams keep stated memories over inferred ones.
- **`htm` command line**, built on Thor (`HTM::CLI`):
  - Groups: `db`, `enrich`, `files`, `robots`, `tags` and `wm`, plus `htm mcp`, `config`, `env` and `version`.
  - Memory commands: `recall`/`search`, `remember`, `show`, `related`, `forget`, `restore`, `deleted`, `purge`, `tag`, `untag`, `propositions`, `stats`, `timeline`, `confirm` and `first_mention`.
  - Every command takes `-c/--config`. The memory commands also take `--robot` and `--json`.
  - Database errors print a suggested fix.
  - The logic lives in `HTM::Admin`. See `docs/guides/cli.md`.
- **MCP server covers the whole API**: 52 tools (was 23), all with snake_case names.
  - `recall` takes `timeframe`, `time_axis`, `as_of`, `metadata`, `query_tags`, `status`, `min_confidence` and `include_history`.
  - New tools cover nodes, tags, files, working memory, robot teams, enrichment, timelines and epistemic status.
  - New resources: `htm://config`, `htm://files` and `htm://prompts/startup`.
- **Startup prompt.** `HTM.startup_prompt(robot_name:, user:, channel:)` tells a robot that it has long-term memory and how to use it (#12).
- **Robot teams** (`HTM::Robots`, built on robot_lab) maintain memory in the background:
  - `tag_curator` merges duplicate tags.
  - `consolidator` merges near-duplicate nodes.
  - `contradiction_detector` retires contradicted nodes.
  - `archivist` digests cold nodes.
  - Run them with `htm robots work|once|status` or `HTM::Robots.start`. Removals are soft deletes.
- **More providers**: `apfel` (Apple's on-device Foundation Models), `claude_code`, `codex` and `copilot`, through the ruby_llm-providers-* gems. All four are chat only.
- **`htm tags graph PREFIX`** writes an interactive force-directed graph of nodes and their shared-tag links to one self-contained HTML file.
- **`htm tags restore_plurals [--apply]`** renames tags that the old singularizer trimmed (`ruby-on-rail`, `necropsi`).
- **`database.statement_timeout`** (`HTM_DATABASE__STATEMENT_TIMEOUT`) is set on every pooled connection.
- **`RobotGroup#member(name)`** and `docs/llms.txt`.

### Changed
- **LM Studio replaces Ollama as the default provider.**
  - Embeddings default to `text-embedding-nomic-embed-text-v1.5`; tags and propositions to `google/gemma-3-4b`.
  - ruby_llm 2.2.3 is required (was 1.x), and calls pass `provider:` explicitly.
- **Embeddings are stored as `sparsevec(2000)`** with no zero padding. `embedding_dimension` now records the real size.
- **Hybrid search takes vector candidates from the whole corpus.** Previously it ranked only nodes that fulltext or tag search had already found, so a semantically close node sharing no keyword or tag was never returned. RRF now fuses three independent rankings (#13).
- **File chunks end on sentences.**
  - `HTM::Loaders::MarkdownChunker` replaces Baran.
  - It cuts at headers, code fences, rules, blank lines, then sentence ends. Overlap repeats whole sentences, and a heading joins the section after it.
  - Chunks never exceed `chunk_size`, and `cursor` is the chunk's real offset in the file.
  - Frontmatter stays on `file_sources` and is no longer copied into the first chunk's text.
- **Database session settings reach every pooled connection.** The pool is process-wide, so `database.pool_size` and `database.statement_timeout` are now global settings. `database.timeout` now sets Sequel's `pool_timeout`; it was ignored.
- **Code reorganized** so every quality gate (RuboCop, Reek, Flay, Flog, Typos) passes:
  - `remember`, `confirm` and `first_mention` live in `HTM::KnowledgeMemory`.
  - The node and search views are shared by the MCP tools and the CLI (`HTM::NodeView`).
  - Large classes are split into collaborators.
- **Development tasks run on asgard** (`.loki` files, repo only). There is no Rakefile.
  - `asgard test` runs the suite in parallel, one database per worker, cutting the run from 48s to 11s.
  - Database docs are generated by pgdd instead of tbls.
- **`RobotGroup` loads shared memory into a member's in-memory working memory** when the member joins, on `sync_robot` and on `transfer_working_memory`. Before, only the database flags changed.
- **Examples refreshed** for event time, the configured models, RubyLLM 2.2 (the Rails chat app) and Ruby 4. `bin/htm` and the examples use the repo's bundle when run from a checkout.

### Breaking API changes
- `HTM.new` no longer takes `db_pool_size:` or `db_query_timeout:`, and `LongTermMemory.new` no longer takes `pool_size:` or `query_timeout:`.
- `LongTermMemory#search_hybrid` takes `candidate_limit:` instead of `prefilter_limit:`.
- `search_by_tags` takes `match: :any`/`:all` instead of `match_all:`.
- `find_query_matching_tags` drops `include_extracted:`; use `query_tag_matches`.
- `TagSearch.query` requires a `SearchFilters`; use `SearchFilters.none` instead of `nil`.
- `HTM::Robots::Actions.supersede_node` drops `allow_weaker:`; use `strict_supersede_node`.
- `WorkingMemory#add` drops `from_recall:` and `last_accessed:`; use `add_entry` with `Entry.recalled`.
- `Session.logger=` is now `Session.attach_logger`, and `register_htm` takes `logger:`.
- `Database.setup` always migrates, and `migrate`, `migration_status` and `seed` no longer take `db_url`.
- `Robots.teams([])` now means the configured teams.
- Removed: `EmbeddingService.pad_embedding`, `SqlBuilder.pad_embedding`, the `:storage_dimension` result key, `ollama_url`, `normalize_ollama_model` and `refresh_ollama_models!`.

### Fixed
- **Search and recall**
  - `search_by_tags` with all tags required always raised `NoMethodError`.
  - `Node#nearest_neighbors` ignored `distance:`.
  - `recall` served stale cached results after `restore` or after `remember` revived a forgotten node (#70, #73, #75).
  - "this week" spanned eight days on Sundays and ignored `week_start`. Current periods ("this month") now run from the start of the period to now (#41, #88).
  - Tag prefix filters and `forget_content` treated `%` and `_` as wildcards (#45, #76).
  - `topic_relationships` counted forgotten memories.
- **Soft delete**
  - The `deleted` scopes never matched a row (#69).
  - `Tag#restore!`, `RobotNode#restore!` and `NodeTag#restore!` raised `Sequel::NoExistingObject`.
  - Tagging again after a soft delete hit a unique-index error (#19, #28).
  - `forget` and `restore` raised a raw PG error for a non-integer id (#42).
- **File loading**
  - `unload_file` left the chunks' tags, robot links, working memory entries and propositions active, and could drop the chunks but keep the source.
  - A file edited within 5 seconds of its last load was skipped (#90).
  - Frontmatter that was not a mapping, or that used aliases, crashed `load_file` (#92).
  - A re-chunked file's old propositions stayed in recall; they are now soft-deleted and restored with their chunk.
- **Background jobs**
  - Concurrent `:fiber` jobs shared one database connection and read each other's results or hung.
  - One duplicate proposition dropped the rest of its batch.
  - Merged nodes kept their stale embedding.
  - Enrichment commands held one transaction for the whole run, so a crash lost hours of work.
- **Tags**
  - The singularizer trimmed names that end in "s" (`AlchemyCMS` became `alchemycm`, `ruby-on-rails` became `ruby-on-rail`, `civil-rights` became `civil-right`).
  - A multi-line tag passed `TagService` validation.
  - `enrich process_tags` linked only the leaf tag, not its parents (#85).
  - "Nodes with tags" counted tag links instead of nodes (#84).
- **Configuration and database**
  - Setting one `HTM_<SECTION>__<KEY>` variable hid the rest of that section of `htm.yml`.
  - `HTM_PROPOSITION__ENABLED=false` was treated as true.
  - Config files ignored `HTM_ENV`.
  - The embedding, tag and proposition timeouts were never applied (#79).
  - OpenAI organization and project and the Azure endpoint never reached ruby_llm (#91).
  - A database user or password containing URL-reserved characters broke the connection URL (#78).
  - `HTM::Database.drop` left `node_relationships` behind (#38).
  - `Database.info` skipped tables (#80).
  - A failed connection left `SequelConfig` half set.
- **Robot groups and MCP**
  - Group names over 56 characters broke every working memory notification (#89).
  - Synced working memory entries were keyed by a string id and duplicated (#46).
  - `failover!` printed into the MCP stdio stream (#87).
  - The MCP server rejected databases configured outside the environment (#33).
  - The MCP server crashed instead of printing a database error hint.
  - `PropositionService` ignored the circuit breaker settings.

### Removed
- `htm_mcp` and `HTM::MCP::CLI`; use `htm`.
- Rake: the `Rakefile`, `lib/tasks/*.rake` and the Railtie's `rake_tasks`.
- The gem-shipped asgard tasks (`HTM.loki_dir`); host applications run `htm` instead.
- The `baran` dependency, tbls, and the Ollama provider.

## [0.0.32] - 2026-05-23

Covers 0.0.21 through 0.0.32, which were released without changelog entries.

### Added
- **`node_relationships` table** (migrations 00008, 00009) with `HTM::Models::NodeRelationship`.
  - Stores weighted, directed edges between nodes that share tags (Jaccard similarity).
  - `GenerateRelationshipsJob`, chained after `GenerateTagsJob`, upserts them. Edges under 0.1 are skipped, and each node keeps at most 50.
- **`sslmode`** is read from and written to database URLs (default `prefer`).
- **Rake tasks**:
  - `htm:db:purge_all` removes soft-deleted and orphaned rows.
  - `htm:jobs:process_propositions` extracts propositions for unprocessed nodes, with progress bars.
  - `htm_mcp rake <task>` runs a task from the MCP CLI.
- **`PropositionService` ignores meta-responses** such as "please provide the text".

### Changed
- Proposition validation limits are configurable: `proposition.min_length`, `max_length` and `min_words`.
- Improved the proposition prompt: it replaces pronouns and adds context to each fact.
- Rake tasks load HTM once, and config validation runs at load time.

### Fixed
- `token_counter` was never set on config load (a typo in the on-load hook).
- Tests could run against a non-test database; the test environment now always overrides `HTM_DATABASE__URL` and aborts unless the database name contains `_test`.
- Circuit breaker state leaked between tests, and so did the mock services after a configuration reset.

### Refactored
- Every method scores under Flog's limit of 50.
- RuboCop reports no offenses (128 resolved).
- Development dependencies moved from the gemspec to the Gemfile.

## [0.0.20] - 2025-12-22
### Added
- **Fiber-based job backend** - New `:fiber` backend for I/O-bound background jobs
  - Uses `async` gem for cooperative concurrency
  - Non-blocking execution ideal for LLM API calls
  - `JobAdapter.enqueue_parallel(jobs)` for concurrent job execution
  - Fiber backend runs jobs with `Async::Barrier` for parallel coordination
- **RememberWorkflow using simple_flow** - Parallel processing pipeline for node enrichment
  - Orchestrates save_node → (embedding, tags, propositions in parallel) → finalize
  - Uses `SimpleFlow::Pipeline` with dependency-based step execution
  - Configurable concurrency model (`:auto`, `:threads`, `:async`)
  - Visualization support: `to_mermaid` and `execution_plan` methods

### Changed
- **async gem is now a required dependency** - Previously optional, now always available
  - Enables fiber-based concurrency for all HTM installations
  - `:fiber` is now the default job backend (was `:thread`)
- **Default job backend changed from `:thread` to `:fiber`** - Better performance for I/O-bound LLM operations

### Removed
- **`JobAdapter.async_available?` method** - No longer needed since async is always available

### Fixed
- **`connection_timeout` default inconsistency** - Unified default to 60 seconds across all files
  - `test/configuration_test.rb`, `docs/guides/configuration.md`, and `db/seeds.rb` now match `defaults.yml`

### Dependencies
- Added `async` (~> 2.0) as required runtime dependency
- Added `simple_flow` for workflow orchestration

## [0.0.19] - 2025-12-21

### Changed
- **Reorganized "Robots!" documentation** - Consolidated 5 robot-related docs into `docs/robots/` subdirectory
  - Created `docs/robots/index.md` as section overview with navigation table and architecture diagram
  - Moved `docs/robots.md` → `docs/robots/why-robots.md`
  - Moved `docs/guides/multi-robot.md` → `docs/robots/multi-robot.md`
  - Moved `docs/guides/robot-groups.md` → `docs/robots/robot-groups.md`
  - Moved `docs/architecture/two-tier-memory.md` → `docs/robots/two-tier-memory.md`
  - Moved `docs/architecture/hive-mind.md` → `docs/robots/hive-mind.md`
  - Updated `mkdocs.yml` navigation with logical information flow
  - Fixed 30+ broken relative links across documentation files
- **Extracted inline SVG graphics to standalone files** - Improved documentation maintainability
  - From `hive-mind.md`: `hive-mind-shared-memory.svg`, `memory-topology.svg`
  - From `two-tier-memory.md`: `two-tier-memory-architecture.svg`, `eviction-priority.svg`, `balanced-strategy-decay.svg`
  - All SVGs now in `docs/assets/images/` and referenced via markdown image syntax

### Fixed
- **ConfigSection.md unrecognized link warning** - Wrapped method signatures in backticks to prevent MkDocs interpreting bracket parameters as links

## [0.0.18] - 2025-12-20
### Added
- **Anyway::Config-based configuration system** - Replaced custom Configuration class with robust multi-source config management
  - **Multi-layer configuration loading** with priority (lowest to highest):
    1. Bundled defaults (`lib/htm/config/defaults.yml`)
    2. XDG user config (`~/.config/htm/htm.yml`)
    3. Project config (`./config/htm.yml`)
    4. Local overrides (`./config/htm.local.yml`) - gitignored for secrets
    5. Environment variables (`HTM_*`)
    6. Programmatic (`HTM.configure` block)
  - **Nested configuration access**: `HTM.config.database.host`, `HTM.config.embedding.model`, etc.
  - **Environment-specific overrides**: Different defaults for development, test, and production environments
  - **Configuration source tracing**: Debug where each configuration value originated
- **YAML-based prompt templates** - Tag and proposition extraction prompts now configurable via YAML
  - Prompts use `%{placeholder}` syntax for runtime interpolation
  - System and user prompts for tag extraction: `tag.system_prompt`, `tag.user_prompt_template`
  - System and user prompts for proposition extraction: `proposition.system_prompt`, `proposition.user_prompt_template`
  - Taxonomy context templates: `tag.taxonomy_context_existing`, `tag.taxonomy_context_empty`
- **New loaders for configuration sources**:
  - `HTM::Loaders::DefaultsLoader` - Loads bundled gem defaults from YAML
  - `HTM::Loaders::XDGConfigLoader` - Loads XDG-compliant user configuration
- **Configuration management example** - New `examples/config_file_example/` directory
  - `show_config.rb` - Demonstrates configuration source tracing
  - Sample configuration files showing override mechanisms
  - Comprehensive README with configuration patterns

### Changed
- **BREAKING: Database environment variables renamed** - Migrate from `HTM_DBURL`/`HTM_DB*` to namespaced format
  - `HTM_DBURL` → `HTM_DATABASE__URL`
  - `HTM_DATABASE` → `HTM_DATABASE__NAME`
  - `HTM_DB_USER` → `HTM_DATABASE__USER`
  - `HTM_DB_PASSWORD` → `HTM_DATABASE__PASSWORD`
  - `HTM_DB_HOST` → `HTM_DATABASE__HOST`
  - `HTM_DB_PORT` → `HTM_DATABASE__PORT`
  - Uses double underscore (`__`) for nested config (Anyway::Config convention)
- **Configuration access patterns updated** - Direct attributes → nested configuration
  - `config.embedding_provider` → `config.embedding.provider`
  - `config.embedding_model` → `config.embedding.model`
  - `config.tag_provider` → `config.tag.provider`
  - `config.tag_model` → `config.tag.model`
  - `config.chunk_size` → `config.chunking.size`
  - `config.chunk_overlap` → `config.chunking.overlap`
- **Removed `config/database.yml`** - Replaced by flexible YAML configuration files
- **Prompt generation refactored** - Hardcoded prompt strings moved to `defaults.yml` templates
- **MCP CLI enhanced** - Improved command handling and configuration output display

### Removed
- **`HTM::Configuration` class** - Replaced by `HTM::Config` using Anyway::Config
- **Legacy database environment variable support** - Must use new `HTM_DATABASE__*` format

### Dependencies
- Added `anyway_config` gem for configuration management

### Migration Guide
Update your environment variables:
```bash
# Old format
export HTM_DBURL="postgresql://user@localhost:5432/htm_development"

# New format
export HTM_DATABASE__URL="postgresql://user@localhost:5432/htm_development"
```

Update configuration access:
```ruby
# Old pattern
HTM.configuration.embedding_model

# New pattern
HTM.config.embedding.model
```

## [0.0.17] - 2025-12-18

### Added
- **HTM_ENV environment variable** - Non-Rails users can now use `HTM_ENV` instead of `RAILS_ENV`
  - Priority: `HTM_ENV` > `RAILS_ENV` > `RACK_ENV` > `'development'`
  - `HTM.env` returns the current environment name
  - `HTM.test?`, `HTM.development?`, `HTM.production?` helper methods
  - Example: `HTM_ENV=test htm_mcp setup`
- **MCP CLI subcommands** - `bin/htm_mcp` now supports multiple commands for database management
  - `htm_mcp setup` / `htm_mcp init` - Initialize database schema
  - `htm_mcp verify` - Verify database connection, extensions, and migration status
  - `htm_mcp stats` - Show memory statistics including database size and file sources
  - `htm_mcp version` - Show HTM version
  - `htm_mcp help` - Comprehensive help with all environment variables
  - `htm_mcp` / `htm_mcp server` / `htm_mcp stdio` - Start MCP server (default behavior)
- **Migration status display** - `htm_mcp verify` now shows applied/pending migrations with +/- indicators
- **Database size in stats** - `htm_mcp stats` displays database size via `pg_size_pretty`
- **Error suggestions** - CLI provides helpful suggestions for common database errors (connection refused, missing database, auth failures, missing extensions)
- **Rails demo application** - Full-featured web UI for exploring HTM capabilities
  - Located in `examples/rails_app/` - minimal Rails 7.2 application
  - **Dashboard** - Overview of memories, robots, tags, and files with quick stats
  - **Memories** - Browse, create, edit, delete, and restore memories with tag filtering
  - **Search** - Semantic search with vector/fulltext/hybrid strategies and strategy comparison mode
  - **Tags** - Hierarchical tag browser with memory counts
  - **Robots** - View robots, switch active robot, see memory associations
  - **Files** - Load markdown files via path or native file picker, directory uploads, sync tracking
  - Dark theme UI using Tailwind CSS
  - Upload progress overlay with stage indicators
  - Error handling with graceful degradation for search failures
- **FileSource#needs_sync? default argument** - Now works without argument by reading file mtime from filesystem
- **RobotGroup MCP tools** - 12 new tools for high-availability robot coordination
  - `CreateGroupTool` - Create a new robot group with shared working memory
  - `ListGroupsTool` - List all active robot groups in the session
  - `GetGroupStatusTool` - Get detailed status of a robot group
  - `JoinGroupTool` - Add a robot to an existing group
  - `LeaveGroupTool` - Remove a robot from a group
  - `GroupRememberTool` - Store memory shared across group members
  - `GroupRecallTool` - Recall memories from a group's shared context
  - `GetGroupWorkingMemoryTool` - Get a group's working memory contents
  - `PromoteRobotTool` - Promote a passive robot to active role
  - `FailoverTool` - Trigger failover to next available robot
  - `SyncGroupTool` - Synchronize group state across members
  - `ShutdownGroupTool` - Gracefully shutdown a robot group
- **RobotGroups MCP resource** - `htm://groups` returns active robot groups and their status
- **MCPGroupSession module** - Session state management for robot groups in MCP server
- **MCP server test suite** - 59 tests with 174 assertions covering all tools and resources

### Changed
- **Renamed `bin/htm_mcp.rb` to `bin/htm_mcp`** - Cleaner executable name without extension
- **MCP server refactored into modules** - Code moved from monolithic file to `lib/htm/mcp/`:
  - `lib/htm/mcp/cli.rb` - CLI command handling
  - `lib/htm/mcp/server.rb` - Server setup and lifecycle
  - `lib/htm/mcp/tools.rb` - Individual MCP tools (11 tools)
  - `lib/htm/mcp/group_tools.rb` - Robot group tools (12 tools)
  - `lib/htm/mcp/resources.rb` - MCP resources (4 resources)
- **README.md MCP section** - Reorganized tools by category (Session & Memory, Robot Group)
- **docs/guides/mcp-server.md** - Comprehensive RobotGroup tools documentation with examples, updated for CLI commands

### Fixed
- **MCP server direct execution** - Added `require 'bundler/setup'` to `bin/htm_mcp` for execution without `bundle exec`
  - Fixes timeout issues when MCP clients invoke the server directly
  - Server now loads gems correctly from Gemfile when run as `./bin/htm_mcp`
- **ontology_test.rb** - Added `configure_htm_with_mocks` to prevent real LLM calls during tests
  - `test_node_creation_without_tags` and `test_empty_tag_array_no_topics` now pass
- **job_adapter_test.rb** - Fixed environment detection test to properly handle `HTM_ENV` priority
  - Test now saves and restores all relevant environment variables (`HTM_ENV`, `RAILS_ENV`, `RACK_ENV`)

## [0.0.15] - 2025-12-06

### Added
- **"Why Robots Instead of Agents?" README section** - Explains terminology choice
  - Opens with Shakespeare quote from Romeo and Juliet
  - Discusses semantic clarity, honest capabilities, avoiding hype cycle
  - Critiques "agent" frameworks that are just prompt wrappers
  - References rich heritage (Čapek's R.U.R., Asimov's Three Laws)
  - Notes cultural personality of robots (R2-D2, Wall-E, Bender)
- **MCP Server documentation** - Comprehensive guide for AI assistant integration
  - Added MCP Server section to README.md with tools/resources reference
  - Created `docs/guides/mcp-server.md` with detailed configuration for Claude Desktop, Claude Code, and AIA
  - Covers all 11 tools (SetRobot, Remember, Recall, Forget, Restore, ListTags, SearchTags, FindByTopic, Stats, GetRobot, GetWorkingMemory)
  - Covers all 3 resources (statistics, tags/hierarchy, memories/recent)
  - Usage examples, session management, and troubleshooting guide
- **HTM Rake Tasks Reference** - Complete documentation for all 44 rake tasks
  - Added rake tasks summary table to README.md Development section
  - Created `docs/development/rake-tasks.md` with detailed reference organized by namespace:
    - Database Tasks (`htm:db:*`) - 16 tasks
    - Documentation Tasks (`htm:doc:*`) - 9 tasks
    - File Loading Tasks (`htm:files:*`) - 7 tasks
    - Job Tasks (`htm:jobs:*`) - 7 tasks
    - Tag Tasks (`htm:tags:*`) - 5 tasks
  - Common workflows, environment variables, and troubleshooting

### Fixed
- **Documentation code examples** - Fixed incorrect API usage in docs/guides/*.md
  - `add_node()` → `remember()`
  - `topic:` named parameter → positional argument in `recall()`
  - `retrieve(key)` → `long_term_memory.retrieve(node_id)`
  - `create_context()` → `working_memory.assemble_context()`
  - Removed invalid parameters: `type:`, `importance:`, `category:`, `related_to:`

## [0.0.14] - 2025-12-05

### Added
- **OpenTelemetry metrics** - Optional observability with zero overhead when disabled
  - New `HTM::Telemetry` module with null object pattern
  - Metrics: `htm.jobs` (counter), `htm.embedding.latency`, `htm.tag.latency`, `htm.search.latency` (histograms), `htm.cache.operations` (counter)
  - Instrumented: `GenerateEmbeddingJob`, `GenerateTagsJob`, search methods, `QueryCache`
  - Enable via `HTM_TELEMETRY_ENABLED=true` or `config.telemetry_enabled = true`
  - Works with 50+ OTLP-compatible backends (Jaeger, Prometheus, Datadog, etc.)
  - Comprehensive documentation in `docs/telemetry.md`
  - 18 new telemetry tests
- **Telemetry demo with Grafana visualization** - `examples/telemetry/`
  - Live dashboard showing HTM metrics (job counts, latencies, cache hit rates)
  - Uses Homebrew-installed Prometheus and Grafana (no Docker required)
  - Auto-configures Prometheus scrape target
  - Pre-built Grafana dashboard JSON for easy import
  - Interactive shutdown prompt for service management
- **`htm:db:create` rake task** - Create database if it doesn't exist (respects `RAILS_ENV`)

### Changed
- **All `htm:db:*` tasks now respect `RAILS_ENV`** - Following Rails conventions
  - Database selection based on environment: `htm_development`, `htm_test`, `htm_production`
  - `rake test` automatically sets `RAILS_ENV=test`
  - Example: `RAILS_ENV=test rake htm:db:setup` operates on `htm_test`
- **`config/database.yml` refactored** - Extracts base name from `HTM_DBURL` and appends environment suffix
  - `HTM_DBURL=postgresql://...htm_development` + `RAILS_ENV=test` → connects to `htm_test`
- **`HTM::Database.default_config` now respects `RAILS_ENV`** - Uses `ActiveRecordConfig.load_database_config`
- **Renamed `htm:db:test` to `htm:db:verify`** - Avoids naming collision with test database namespace
  - `htm:db:verify` verifies database connection
  - `RAILS_ENV=test rake htm:db:*` operates on test database

## [0.0.13] - 2025-12-04

### Changed
- **MarkdownChunker now uses Baran gem** - Replaced custom ParagraphChunker with Baran's `MarkdownSplitter`
  - Respects markdown structure (headers, code blocks, horizontal rules)
  - Configurable `chunk_size` and `chunk_overlap` settings
  - Returns cursor positions for each chunk
- **Fuzzy tag search with trigram matching** - Tags now searchable with fuzzy matching via pg_trgm
- **LongTermMemory modularization** - Refactored into separate concerns for better maintainability
  - Search optimizations for vector, fulltext, and hybrid strategies

### Fixed
- **Configurable limits** - The following are now configurable (previously hard-coded):
  - `max_embedding_dimension` (default: 2000)
  - `max_tag_depth` (default: 4)
  - Circuit breaker settings: `failure_threshold`, `reset_timeout`, `half_open_max_calls`
  - Relevance scoring weights: `semantic_weight`, `tag_weight`, `recency_weight`, `access_weight`
  - `relevance_recency_half_life_hours` (default: 168 = 1 week)

## [0.0.11] - 2025-12-02

### Added
- **MCP Server and Client** - Model Context Protocol integration for AI assistants
  - `bin/htm_mcp.rb` - FastMCP-based server exposing HTM tools:
    - `SetRobotTool` - Set robot identity for the session (per-client isolation)
    - `GetRobotTool` - Get current robot information
    - `GetWorkingMemoryTool` - Retrieve working memory for session restore
    - `RememberTool` - Store information with tags and metadata
    - `RecallTool` - Search memories with vector/fulltext/hybrid strategies
    - `ForgetTool` / `RestoreTool` - Soft delete and restore memories
    - `ListTagsTool` - List tags with optional prefix filtering
    - `StatsTool` - Memory usage statistics
  - Resources: `htm://statistics`, `htm://tags/hierarchy`, `htm://memories/recent`
  - STDERR logging to avoid corrupting MCP JSON-RPC protocol
  - Session-based robot identity via `MCPSession` module
  - `examples/mcp_client.rb` - Interactive chat client using ruby_llm-mcp:
    - Prompts for robot name on startup (or uses `HTM_ROBOT_NAME` env var)
    - Session restore: offers to restore working memory from previous session
    - Interactive chat loop with Ollama LLM (gpt-oss model)
    - Tool call logging for visibility
    - Slash commands: `/tools`, `/resources`, `/stats`, `/tags`, `/clear`, `/help`, `/exit`
- **Session restore feature** - MCP client can restore previous session context
  - `GetWorkingMemoryTool` returns all nodes in working memory for a robot
  - Client prompts user to restore previous session on startup
  - Working memory injected into chat context for continuity

### Fixed
- **GetWorkingMemoryTool** now uses `joins(:node)` to exclude soft-deleted nodes
- **StatsTool** fixed scope error (`Node.active` → `Node.count` with default_scope)
- **MCP tool response parsing** - Extract `.text` from `RubyLLM::MCP::Content` objects

## [0.0.10] - 2025-12-02

### Added
- **Robot groups example with multi-process synchronization** - New `examples/robot_groups/` directory
  - `RobotGroup` class for coordinating multiple robots with shared working memory
  - `WorkingMemoryChannel` for real-time sync via PostgreSQL LISTEN/NOTIFY
  - `same_process.rb` - Single-process demo of robot groups with failover
  - `multi_process.rb` - Cross-process coordination with separate Ruby processes
  - `robot_worker.rb` - Worker process for multi-process demo
  - Demonstrates high-availability patterns: active/passive roles, warm standby, instant failover
- **Examples directory README** - Comprehensive documentation for all example programs
  - Describes 9 example programs across standalone scripts and application examples
  - Usage instructions, features, and directory structure
  - Quick reference table for choosing the right example

### Changed
- **YARD documentation updates** - Added documentation for metadata parameter support


### Changed
- **Refactored working memory persistence to robot_nodes join table** - Simpler, more efficient schema
  - Added `working_memory` boolean column to `robot_nodes` table (default: false)
  - Partial index `idx_robot_nodes_working_memory` for efficient queries on active working memory
  - Working memory state now tracked per robot-node relationship
  - `remember()` and `recall()` now set `working_memory = true` when adding to working memory
  - Eviction sets `working_memory = false` on evicted nodes
- **Updated `mark_evicted` signature** - Now requires `robot_id:` and `node_ids:` keyword arguments
- **Added space check to `remember()`** - Now evicts old memories before adding if working memory is full (was missing, only `recall()` had this check)

### Added
- **`RobotNode.in_working_memory` scope** - Query nodes currently in a robot's working memory
- **`Robot#memory_summary[:in_working_memory]`** - Now uses efficient scope instead of separate table

### Removed
- **`working_memories` table** - Replaced by `working_memory` boolean on `robot_nodes`
- **`WorkingMemoryEntry` model** - No longer needed
- **Migration `00008_create_working_memories.rb`** - Replaced by simpler approach

### Migration
| Migration | Table | Description |
|-----------|-------|-------------|
| `00009_add_working_memory_to_robot_nodes.rb` | `robot_nodes` | Adds working_memory boolean column |

## [0.0.9] - 2025-11-29

### Changed
- **Consolidated database migrations** - Reduced 14 migrations to 8 clean migrations
  - Each migration now handles exactly one table
  - Removed incremental add/remove column migrations
  - All indexes, constraints, and foreign keys included in table creation
  - Migrations ordered by dependencies (extensions, then tables with FKs)
  - Migration files now use simple numeric prefixes (00001-00008)

### Migration Files
| Migration | Table | Description |
|-----------|-------|-------------|
| `00001_enable_extensions.rb` | (extensions) | Enables vector and pg_trgm |
| `00002_create_robots.rb` | `robots` | Robot registry |
| `00003_create_file_sources.rb` | `file_sources` | Source file metadata |
| `00004_create_nodes.rb` | `nodes` | Core memory storage |
| `00005_create_tags.rb` | `tags` | Tag names |
| `00006_create_node_tags.rb` | `node_tags` | Node-tag join table |
| `00007_create_robot_nodes.rb` | `robot_nodes` | Robot-node join table |
| `00008_create_working_memories.rb` | `working_memories` | Per-robot working memory |

## [0.0.8] - 2025-11-29

### Added
- **Circuit breaker pattern for LLM services** - Prevents cascading failures from external APIs
  - New `HTM::CircuitBreaker` class with configurable thresholds
  - Three states: `:closed` (normal), `:open` (failing fast), `:half_open` (testing recovery)
  - Configurable `failure_threshold` (default: 5), `reset_timeout` (default: 60s)
  - Thread-safe implementation with Mutex protection
  - Integrated into `EmbeddingService` and `TagService`
  - Background jobs handle `CircuitBreakerOpenError` gracefully
- **Thread-safe WorkingMemory** - All public methods now protected by Mutex
  - `add`, `remove`, `has_space?`, `evict_to_make_space` synchronized
  - `assemble_context`, `token_count`, `utilization_percentage`, `node_count` synchronized
  - Internal helpers renamed to `*_unlocked` variants for safe internal use
- **Observability module** (`HTM::Observability`) for system monitoring
  - `connection_pool_stats` - Pool health with warning/critical/exhausted status
  - `circuit_breaker_stats` - Service circuit breaker states
  - `query_timing_stats` - Query performance metrics (avg, min, max, p50, p95, p99)
  - `service_timing_stats` - Embedding/tag generation timing
  - `memory_stats` - Process memory usage
  - `health_check` - Comprehensive system health verification
  - `healthy?` - Quick boolean health check
  - Configurable thresholds: 75% warning, 90% critical for connection pool
- **Comprehensive test suites**:
  - `test/circuit_breaker_test.rb` - 13 tests for circuit breaker states and transitions
  - `test/embedding_service_test.rb` - 19 tests for validation, generation, and circuit breaker
  - `test/observability_test.rb` - 10 tests for observability module
  - Updated `test/tag_service_test.rb` - Added 4 circuit breaker tests (total 33 tests)
  - Expanded `test/integration_test.rb` - Added 13 new integration tests
- **Architecture review document** - Comprehensive multi-perspective codebase review
  - Reviews from 8 specialist perspectives (Systems, Domain, Security, etc.)
  - Located at `.architecture/reviews/comprehensive-codebase-review.md`
- **Enhanced YARD documentation** for all error classes with examples

### Changed
- **CircuitBreakerOpenError** now extends `HTM::Error` (was `EmbeddingError`)
  - Allows both EmbeddingService and TagService to use it
- **EmbeddingService and TagService** re-raise `CircuitBreakerOpenError` without wrapping
  - Enables proper circuit breaker behavior in calling code
- **GenerateEmbeddingJob and GenerateTagsJob** log warnings for circuit breaker open state
  - Graceful degradation when LLM services are unavailable

### Removed
- **`embedding_dimension` column from nodes table** - Unused since embeddings are always padded to 2000
- **`embedding_model` column from nodes table** - Not needed for current use cases

## [0.0.7] - 2025-11-28

### Security
- **Fixed SQL injection vulnerabilities** in multiple locations:
  - `LongTermMemory#build_timeframe_condition` - Now uses `connection.quote`
  - `LongTermMemory#topic_relationships` - Now uses parameterized queries ($1, $2)
  - `Node#similarity_to` - Added embedding validation and proper quoting
  - `Database#run_activerecord_migrations` - Uses `sanitize_sql_array`
- **Removed hardcoded database credentials** from default configuration

### Added
- **Thread-safe cache statistics** - Added `Mutex` synchronization for `@cache_stats`
- **Input validation for `remember` method** - Validates content size and tag format
- **URL format validation** - `Database.parse_connection_url` now validates scheme, host, and database name
- **Encoding fallback in MarkdownLoader** - UTF-8 with binary fallback for non-UTF-8 files
- **File size validation** - MarkdownLoader enforces 10 MB maximum file size
- **New test suites**:
  - `test/configuration_test.rb` - Configuration validation tests
  - `test/working_memory_test.rb` - Working memory operations and eviction tests
  - `test/tag_service_test.rb` - Tag validation and extraction tests

### Changed
- **Wrapped `LongTermMemory#add` in transaction** - Ensures atomicity for node creation
- **Updated documentation** - Removed outdated TimescaleDB references, added pgvector and async processing info
- **Defensive copies in WorkingMemory** - Uses `.dup` in `assemble_context` to prevent mutation
- **Embedding validation** - `Node#similarity_to` validates embedding is array of finite numbers

### Fixed
- **N+1 query in `search_with_relevance`** - Added `batch_load_node_tags` helper
- **Bare rescue in `get_node_tags`** - Now catches specific `ActiveRecord::RecordNotFound`

## [0.0.6] - 2025-11-28

### Added
- **Automatic timeframe extraction from queries** - No LLM required
  - `TimeframeExtractor` service parses natural language time expressions
  - Uses `chronic` gem for robust date/time parsing
  - Supports standard expressions: "yesterday", "last week", "this morning", etc.
  - `FEW` constant (3) maps "few", "a few", "several" to numeric values
  - "recently"/"recent" without units defaults to 3 days
  - Custom weekend handling: "weekend before last", "N weekends ago"
  - Returns cleaned query with temporal expression removed
- **Flexible `timeframe` parameter in `recall` method** - Multiple input types:
  - `nil` - No time filter (searches all time)
  - `Date` / `DateTime` / `Time` - Entire day (00:00:00 to 23:59:59)
  - `Range` - Exact time window
  - `String` - Natural language parsing via Chronic
  - `:auto` - Extract timeframe from query text automatically
  - `Array<Range>` - Multiple time windows OR'd together
- **`HTM::Timeframe` normalizer class** - Converts all input types to Range or Array<Range>
  - `Timeframe.normalize(input, query:)` handles all conversions
  - `Timeframe.valid?(input)` validates timeframe input
  - Returns `Result` struct with `:timeframe`, `:query`, `:extracted` when using `:auto`
- **Configurable week start** - `HTM.configuration.week_start`
  - Options: `:sunday` (default) or `:monday`
  - Passed to Chronic for "last week" and similar expressions
- **Timeframe demo** - `examples/timeframe_demo.rb` showcasing all input types
  - Run with `rake timeframe_demo`
- **New rake task**: `rake timeframe_demo` to run the demo

### Changed
- **`recall` method** now accepts all new timeframe input types
- **`validate_timeframe!`** uses `HTM::Timeframe.valid?` for validation
- **`LongTermMemory` search methods** support `nil` and `Array<Range>` timeframes
  - `apply_timeframe_scope` handles OR conditions for multiple ranges

### Dependencies
- Added `chronic` gem for natural language date parsing

## [0.0.5] - 2025-11-28

### Added
- **Semantic tag matching for queries** - Query tags are now extracted using LLM
  - Uses same `TagService.extract()` process as node storage
  - 3-step search strategy: exact match → prefix match → component match
  - Component matching searches right-to-left (most specific first)
  - Replaces naive keyword substring matching
- **New rake tasks for database maintenance**:
  - `htm:db:stats` - Show record counts for all HTM tables with breakdowns
  - `htm:db:rebuild:embeddings` - Clear and regenerate all embeddings with progress bar
  - `htm:tags:rebuild` - Clear and regenerate all tags with progress bar
- **Progress bar support** - Added `ruby-progressbar` gem for long-running rake tasks
- **CLI demo enhancements** (`examples/cli_app/htm_cli.rb`):
  - Shows extracted tags, searched tags, and matched tags during recall
  - Generates context-aware responses using RubyLLM with Ollama
  - Stores LLM responses in long-term memory for learning

### Changed
- **Improved tag extraction prompt** with CRITICAL CONSTRAINTS to prevent:
  - Circular references (concept at both root and leaf)
  - Self-containment (parent containing itself as descendant)
  - Duplicate segments in hierarchy path
  - Redundant duplicates across branches
- **TagService validation** now programmatically enforces:
  - Self-containment detection (root == leaf)
  - Duplicate segment detection in hierarchy path
  - Maximum depth reduced from 5 to 4 levels
- **`find_query_matching_tags` method** completely rewritten:
  - Now uses LLM-based semantic extraction instead of keyword matching
  - Returns both extracted and matched tags via `include_extracted: true` option

### Fixed
- Tag search no longer matches unrelated tags via substring (e.g., "man" matching "management")

## [0.0.4] - 2025-11-28

### Added
- **Markdown file loader** - Load markdown files into long-term memory
  - `FileSource` model to track loaded files with metadata and sync status
  - `MarkdownLoader` with YAML frontmatter extraction
  - `MarkdownChunker` for splitting content into semantic chunks (uses Baran gem)
  - DELTA_TIME tolerance (5 seconds) for reliable file change detection
- **New HTM API methods** for file operations:
  - `htm.load_file(path, force: false)` - Load single markdown file
  - `htm.load_directory(path, pattern: '**/*.md', force: false)` - Load directory
  - `htm.nodes_from_file(path)` - Query nodes from a loaded file
  - `htm.unload_file(path)` - Unload file and soft-delete its chunks
- **File loading rake tasks**:
  - `htm:files:load[path]` - Load a markdown file
  - `htm:files:load_dir[path,pattern]` - Load directory with glob pattern
  - `htm:files:list` - List all loaded file sources
  - `htm:files:info[path]` - Show details for a loaded file
  - `htm:files:unload[path]` - Unload a file from memory
  - `htm:files:sync` - Re-sync all loaded files (reload changed files)
  - `htm:files:stats` - Show file loading statistics
- **FileSource model features**:
  - `needs_sync?(mtime)` with DELTA_TIME tolerance for mtime comparison
  - `frontmatter_tags`, `title`, `author` accessors for frontmatter data
  - `soft_delete_chunks!` for bulk soft-delete of associated nodes
  - `by_path` scope for path-based lookups
- **New example**: `examples/file_loader_usage.rb` demonstrating all file operations
- **New tests**: FileSource model tests (19) and MarkdownLoader tests (18)

### Changed
- Node model now has optional `source_id` foreign key to FileSource
- Node model has `chunk_position` column for ordering chunks within a file

## [0.0.2] - 2025-11-28

### Added
- **Soft delete for memory nodes** - `forget()` now soft deletes by default (recoverable)
  - `restore(node_id)` to recover soft-deleted nodes
  - `purge_deleted(older_than:, confirm:)` to permanently remove old deleted nodes
  - Permanent delete requires `soft: false, confirm: :confirmed`
  - `deleted_at` column and scopes: `Node.deleted`, `Node.with_deleted`
- **Tag hierarchy visualization** - Export tag trees in multiple formats
  - `Tag.all.tree` returns nested hash structure
  - `Tag.all.tree_string` returns directory-style text tree
  - `Tag.all.tree_mermaid` generates Mermaid flowchart syntax
  - `Tag.all.tree_svg` generates SVG with dark theme, transparent background
  - Rake tasks: `htm:tags:tree`, `htm:tags:mermaid`, `htm:tags:svg`, `htm:tags:export`
  - All rake tasks accept optional prefix filter parameter
- **Per-robot working memory persistence** - Optional database-backed working memory
  - New `working_memories` table for state restoration after process restart
  - `WorkingMemoryEntry` model with `sync`, `load`, `clear` methods
  - Enables cross-robot observability in hive mind architecture
- **Temporal filtering in recall** - Parse timeframe strings (seconds/minutes/hours)
- **Integration tests** for embeddings, vector search, and recall options
- **Multi-provider LLM support via RubyLLM** - HTM now supports 9 LLM providers:
  - OpenAI (`text-embedding-3-small`, `gpt-4o-mini`)
  - Anthropic (`claude-3-haiku-20240307`)
  - Google Gemini (`text-embedding-004`)
  - Azure OpenAI
  - Ollama (default, local-first)
  - HuggingFace Inference API
  - OpenRouter
  - AWS Bedrock
  - DeepSeek
- Provider-specific configuration attributes for all supported providers
- `HTM::Configuration#configure_ruby_llm` method for provider credential setup
- `SUPPORTED_PROVIDERS` constant listing all available providers
- `DEFAULT_DIMENSIONS` hash with typical embedding dimensions per provider
- Architecture documentation using ai-software-architect framework
- Comprehensive ADRs (Architecture Decision Records) for all major design decisions

### Changed
- **Embedding generator now uses `RubyLLM.embed()`** instead of raw HTTP calls to Ollama
- **Tag extractor now uses `RubyLLM.chat()`** instead of raw HTTP calls to Ollama
- **Sinatra integration moved** to `lib/htm/integrations/sinatra.rb` (require path changed)
- **Hybrid search includes nodes without embeddings** using 0.5 default similarity
- Configuration validation now checks provider is in `SUPPORTED_PROVIDERS`
- MkDocs documentation reorganized with tbls schema docs integration
- Updated CLAUDE.md with multi-provider documentation and examples

### Removed
- Unused `nodes.in_working_memory` column (was never set to true)
- Unused `robots.metadata` column (never referenced in codebase)
- One-off test scripts replaced with proper Minitest integration tests

### Fixed
- Sinatra session secret error (Rack requires 64+ bytes)
- Thread-safe database connection in Sinatra integration
- tbls database documentation rake task configuration

## [0.0.1] - 2025-10-25

### Added
- Initial release of HTM (Hierarchical Temporal Memory)
- Two-tier memory system:
  - Working memory: Token-limited, in-memory active context
  - Long-term memory: Durable PostgreSQL/TimescaleDB storage
- Core memory operations:
  - `add_node`: Store memories with metadata, embeddings, and relationships
  - `recall`: RAG-based retrieval with temporal and semantic search
  - `retrieve`: Direct memory lookup by key
  - `forget`: Explicit deletion with confirmation requirement
  - `create_context`: Assemble LLM context from working memory
- Multi-robot "hive mind" architecture:
  - Shared global memory database
  - Robot attribution tracking
  - Robot registry and activity monitoring
  - Cross-robot knowledge sharing
- Search strategies:
  - Vector search: Semantic similarity using pgvector
  - Full-text search: Keyword matching with PostgreSQL full-text search
  - Hybrid search: Combined pre-filter + vector reranking
  - Temporal filtering: Time-range queries with TimescaleDB
- Context assembly strategies:
  - Recent: Most recently accessed memories first
  - Important: Highest importance score first
  - Balanced: Hybrid with time-decay function (default)
- Working memory management:
  - Configurable token limits (default: 128,000)
  - Hybrid eviction strategy (importance + recency)
  - LRU access tracking
  - Automatic eviction to long-term storage
- Long-term memory features:
  - PostgreSQL 17+ with TimescaleDB 2.22.1
  - Vector embeddings with pgvector 0.8.1 (HNSW indexing)
  - Full-text search with pg_trgm
  - Relationship graphs between memories
  - Tag system for categorization
  - Operations logging and audit trail
  - Memory statistics and analytics
- Embedding service:
  - Default: Ollama with gpt-oss model (local-first)
  - Support for multiple providers (OpenAI, Cohere, local)
  - Configurable models and endpoints
  - Accurate token counting with tiktoken_ruby
- Database schema:
  - `nodes`: Core memory storage with embeddings
  - `relationships`: Graph connections between memories
  - `tags`: Flexible categorization system
  - `robots`: Robot registry and activity tracking
  - `operations_log`: Audit trail for all operations
  - TimescaleDB hypertables for time-series optimization
  - PostgreSQL views for statistics
- Memory types:
  - `:fact`: Factual information
  - `:context`: Contextual information
  - `:code`: Code snippets and technical content
  - `:preference`: User preferences
  - `:decision`: Architectural and strategic decisions
  - `:question`: Questions and queries
- Memory metadata:
  - Importance scoring (0.0-10.0)
  - Token counting
  - Timestamps (created_at, last_accessed)
  - Robot attribution
  - Categories and tags
  - Relationships to other memories
- Robot identification:
  - UUID-based robot_id (auto-generated)
  - Optional human-readable robot_name
  - Robot registry with activity tracking
  - Memory attribution by robot
- Never-forget philosophy:
  - Memories never automatically deleted
  - Eviction moves to long-term storage (no data loss)
  - Explicit confirmation required for deletion (`:confirmed` symbol)
  - All deletions logged for audit trail
- Database utilities:
  - Schema creation and migration scripts
  - Extension installation (TimescaleDB, pgvector, pg_trgm)
  - Hypertable configuration
  - Compression policies
  - Index creation for performance
- Development tools:
  - Comprehensive test suite (Minitest)
  - Example scripts and usage patterns
  - Rakefile with common tasks
  - Environment configuration with direnv
- Documentation:
  - README with quick start guide
  - SETUP.md with detailed installation instructions
  - CLAUDE.md for AI assistant context
  - Architecture documentation in `.architecture/`
  - Inline code documentation

### Dependencies
- Ruby 3.0+
- PostgreSQL 17+
- TimescaleDB 2.22.1
- pgvector 0.8.1
- pg gem (~> 1.5)
- pgvector gem (~> 0.8)
- connection_pool gem (~> 2.4)
- tiktoken_ruby gem (~> 0.0.9)
- ruby-llm gem (~> 0.7.1)

### Database Requirements
- PostgreSQL 17+ with extensions:
  - timescaledb (2.22.1+)
  - vector (0.8.1+)
  - pg_trgm (1.6+)
- Recommended: TimescaleDB Cloud or local TimescaleDB installation

### Environment Variables
- `HTM_DBURL`: PostgreSQL connection string (required)
- `OLLAMA_URL`: Ollama API endpoint (default: http://localhost:11434)

### Notes
- This is an initial release focused on core functionality
- Database schema is stable but may evolve in future versions
- Embedding models and providers are configurable
- Working memory size is user-configurable
- See ADRs for detailed architectural decisions and rationale

[Unreleased]: https://github.com/madbomber/htm/compare/v0.4.1...HEAD
[0.4.1]: https://github.com/madbomber/htm/compare/v0.4.0...v0.4.1
[0.4.0]: https://github.com/madbomber/htm/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/madbomber/htm/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/madbomber/htm/compare/v0.1.1...v0.2.0
[0.1.1]: https://github.com/madbomber/htm/compare/v0.1.0...v0.1.1
[0.1.0]: https://github.com/madbomber/htm/compare/v0.0.32...v0.1.0
[0.0.32]: https://github.com/madbomber/htm/compare/v0.0.20...v0.0.32
[0.0.20]: https://github.com/madbomber/htm/compare/v0.0.19...v0.0.20
[0.0.19]: https://github.com/madbomber/htm/compare/v0.0.18...v0.0.19
[0.0.18]: https://github.com/madbomber/htm/compare/v0.0.17...v0.0.18
[0.0.17]: https://github.com/madbomber/htm/compare/v0.0.15...v0.0.17
[0.0.15]: https://github.com/madbomber/htm/compare/v0.0.14...v0.0.15
[0.0.14]: https://github.com/madbomber/htm/compare/v0.0.13...v0.0.14
[0.0.13]: https://github.com/madbomber/htm/compare/v0.0.11...v0.0.13
[0.0.11]: https://github.com/madbomber/htm/compare/v0.0.10...v0.0.11
[0.0.12]: https://github.com/madbomber/htm/compare/v0.0.10...v0.0.12
[0.0.10]: https://github.com/madbomber/htm/compare/v0.0.9...v0.0.10
[0.0.9]: https://github.com/madbomber/htm/compare/v0.0.8...v0.0.9
[0.0.8]: https://github.com/madbomber/htm/compare/v0.0.7...v0.0.8
[0.0.7]: https://github.com/madbomber/htm/compare/v0.0.6...v0.0.7
[0.0.6]: https://github.com/madbomber/htm/compare/v0.0.5...v0.0.6
[0.0.5]: https://github.com/madbomber/htm/compare/v0.0.4...v0.0.5
[0.0.4]: https://github.com/madbomber/htm/compare/v0.0.2...v0.0.4
[0.0.2]: https://github.com/madbomber/htm/compare/v0.0.1...v0.0.2
[0.0.1]: https://github.com/madbomber/htm/releases/tag/v0.0.1
