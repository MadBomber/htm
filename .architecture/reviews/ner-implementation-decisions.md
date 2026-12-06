# NER implementation (issue #121): decision log

Decisions made by Claude while coordinating the sub-agent team, for review
after the implementation is complete. Nothing here has been committed.

## Scope and process

| # | Decision | Why |
|---|----------|-----|
| P1 | Implement all five phases of issue #121, with the design corrections from the issue review. | The request was "implement the NER features"; the review corrections were not objected to. |
| P2 | Work in the `develop` working tree, no branch, no commits. | Standing rule: never commit without being told to. |
| P3 | Four stages: foundation alone; retrieval and robots in parallel; CLI, MCP and docs in parallel; final integration by the coordinator. | Later stages depend on the foundation's models and the retrieval API. Parallel agents own disjoint files. |
| P4 | Parallel agents test against their own worker database (`TEST_ENV_NUMBER`, `htm2_test` and up). | `htm_test` cannot be shared by concurrent test runs. |
| P5 | `asgard quality` (all gates) runs at the end of every stage, when no other agent is running tests. During parallel stages agents run the individual non-test gates (`rubocop_check`, `reek_check`, `flog_check`, `flay_check`, `typos_check`, ...) plus their own test files. | `asgard quality` includes `test_check`, which uses every worker database and would collide with agents testing in parallel. |

## Design

| # | Decision | Why |
|---|----------|-----|
| D1 | Config section is `entity` (singular); env vars `HTM_ENTITY__*`. | Matches `tag`, `embedding`, `proposition`. The issue's `entities` was inconsistent. |
| D2 | Extraction is off by default (`entity.enabled: false`). | One more LLM call per node; quality on `gemma-3-4b` is unmeasured. |
| D3 | Entity extraction is its own job and LLM call, not combined with tags. | Independent retries and providers, like the other jobs. |
| D4 | Proposition nodes inherit entities from their source by string match; no LLM call. | Avoids multiplying LLM calls by the number of propositions; propositions already use full names. |
| D5 | Default types: person, organization, location, product, event. No date/time/money/quantity/percent. | `HTM::EventTime` owns dates; the others need no identity rows. |
| D6 | Character offsets are computed in Ruby, not requested from the LLM. | LLM offsets are unreliable. |
| D7 | No `entities.embedding` column; no stored `mention_count`/`first_seen_at`/`last_seen_at`. | Embedding is not needed until trigram matching proves insufficient. Stored counters drift on soft delete/restore; they are computed by query. |
| D8 | Merges set `merged_into_id` and never rewrite `node_entities`. | Undoing a merge is clearing one column. |
| D9 | `node_entities` is unique on (node_id, entity_id, surface_text). | Retried jobs and rebuilds must not duplicate mentions. |
| D10 | When entities are enabled the tag prompt asks for no tags naming people/organizations/places. | Avoids tags duplicating entities. |
| D11 | Existing-entity context in the prompt is capped (`entity.context_limit`, default 20 per type). | Small local models degrade with long prompts. |
| D12 | Ambiguous fuzzy matches create a new entity; the `entity_curator` team merges later. | The issue requires that ambiguous cases are never merged silently. |

## Later decisions

### After stage 1 (foundation)

| # | Decision | Why |
|---|----------|-----|
| L1 | Default `entity.resolution` is `:exact`, not the issue's `:auto`. Accepted from the foundation agent. | A fuzzy pick when a mention is written cannot be undone; a later merge by `entity_curator` can. |
| L2 | Accepted the foundation agent's extra edits outside its listed files (`Guarded#failing_as`, shared `enqueue` in `NodeEnrichment`, `SequelConfig::MODEL_FILES`, `HTM::EntityText`). | They were needed to pass the duplication and smell gates without touching baselines. |
| L3 | `db/schema.sql` was dumped from `htm_test`, not `htm_development`. | `htm_development` on this machine has drifted from the committed schema on older tables (missing foreign keys and identity columns); dumping from it gave 43 unrelated deletions. **For your attention: the development database drift predates this work and is not fixed.** |
| L4 | Propositions inherit entities after every propositions job, whether or not `entity.enabled` is set. | Manually linked entities should reach propositions too. |
| L5 | Working-memory entity prioritization and LLM-written "entity briefs" (issue section 8) are not built. | The issue words them as possibilities ("could"); they need a design of their own and are not in the acceptance criteria. |
| L6 | The hybrid-ranking entity signal detects entities in the query by matching known names and aliases, with no LLM call. | Recall must stay fast and must not depend on an LLM. |
| L7 | `:auto` resolution asks an LLM only when several fuzzy candidates exist; "unsure" creates a new entity. | Matches the issue's layered resolution and "never merged silently". |
| L8 | Entity co-occurrence edges must fit the existing `node_relationships` table; no schema change without stopping to report. | Keeps stage 2 agents from making conflicting schema changes. |

Stage 1 result: `asgard quality` passed (1378 test runs, 0 failures; RuboCop, Reek, Flog, Flay, Typos, Bundler Audit pass; Exhale and SCRAP warn with nothing introduced; ArchSpec, ERBLint, Fasterer, jscpd skip as not configured).

### After stage 2 (retrieval, robots)

| # | Decision | Why |
|---|----------|-----|
| L9 | Relationship edge weight is `max(tag Jaccard, entity Jaccard)`; `origin` names the winning source (`tag_cooccurrence` or `entity_cooccurrence`). Accepted from the robots agent. | The table allows one edge per pair; a max keeps the weight a real Jaccard value of the named origin. No schema change. |
| L10 | An entity pair the `entity_curator` has judged is never re-examined. | `unmerge!` changes `updated_at`; the node convention (re-review on change) would let the curator redo a merge a person had undone. |
| L11 | `entity_curator` obvious-case rules are conservative: spelling, leading honorifics (people), legal suffixes (organizations; "Acme Inc" vs "Acme Ltd" still goes to a robot). `min_similarity` 0.6, as for `tag_curator`. | Wrong automatic merges cost more than an LLM call. Note: 0.6 misses pairs like "Acme"/"Acme Corp" (about 0.5). |
| L12 | `GenerateEntitiesJob.rebuild` deletes hand-linked mentions too. The CLI help and prompt must say so. | Hand-linked and extracted mentions cannot be told apart in the schema. A `source` column on `node_entities` would fix it; deferred. |
| L13 | The entity signal in hybrid search is a fourth RRF source, the same size as a first place in vector or fulltext. Hybrid results now break exact ties by id. | Fits the existing fusion design. It lifts entity nodes but does not force them first; use `entity:` to filter. |
| L14 | A name shared by entities of different types: a recall filter covers all of them unless `entity_type` narrows it; the entity API methods raise and ask for the id or type. | A filter returning nothing is worse than a broad one; a write to the wrong entity is worse than an error. |
| L15 | `forget_entity` soft-deletes the nodes and leaves the entity row and aliases. | `restore` then brings the mentions back. |
| L16 | `timeline(entity:)` returns one history seeded from the entity's latest 200 active nodes and follows only older states. | Following links both ways pulled in unrelated sources of digests. |
| L17 | `HTM#recall` lists the four entity keywords explicitly (18 keywords in all). | An existing test and the Reek configuration require every keyword in the signature. |
| L18 | Pronouns and bare generic references ("she", "the company") are dropped as surface texts. Assigned in stage 3. | Stored as aliases they would give that entity a boost for any query containing the word. |
| L19 | Not done, for your attention: (a) no index serving name-only lookups on `entities`; fine at current sizes; (b) column comments on `node_relationships.origin`/`.weight` still name only tag origins, and changing them needs a migration; (c) the existing tag-edge query does not exclude soft-deleted target nodes (predates this work); (d) search filter values containing `?` can confuse Sequel's placeholder scan, an existing exposure in the metadata filter too; (e) entity mentions written by the background job do not clear an HTM instance's query cache, same as tags and embeddings. | Each is outside the feature or needs its own change. |

Stage 2 result: `asgard quality` on the combined tree passed (1550 test runs, 4198 assertions, 0 failures; RuboCop 245 files clean; Reek 0; Flay 0; Flog 0 failures; Typos and Bundler Audit pass; Exhale 66 already there, 0 introduced; SCRAP 0 structure errors).

### During stage 3 (CLI, MCP, docs)

| # | Decision | Why |
|---|----------|-----|
| L20 | A mention whose surface text or canonical name is a pronoun or bare generic reference is dropped entirely (no link, no alias). Applies to extracted mentions only. | If the node names the entity elsewhere, that mention already links it; if it only says "she", the model is guessing from the known-entity list, and a wrong link hurts entity-filtered recall. An entity really named "It" must be linked by hand. |
| L21 | MCP `forget_entity` requires `confirm: 'confirmed'` and is the only entity tool marked destructive. | Matches `HTM#forget_entity` and `purge_deleted`; the other write tools are reversible. |
| L22 | `entity_curator` candidates were reworked after the docs agent measured that most real duplicates scored below the 0.6 trigram threshold ("Acme"/"Acme Inc" 0.56, "A. Chen"/"Alice Chen" 0.50). Candidates are now trigram similarity >= 0.6 **or** one name contained in the other after titles/legal forms are stripped. | No trigram measure separates real duplicates from unrelated names ("Dr. Chen"/"Alice Chen" 0.63 vs "Alice Chen"/"Alice Cooper" 0.64 on word similarity). |
| L23 | The honorific rule auto-merges only when two or more words remain after the title. "Mr. Chen"/"Mrs. Chen" and "Dr. Chen"/"Chen" go to a robot. | A title plus a surname does not identify a person. |
| L24 | CLI: `--entity` is repeatable (names may contain commas); `remember --entities NAME:TYPE`; `forget --entity` refuses `--permanent`; `timeline` with both a query and `--entity` is an error; `enrich process_entities` runs when asked by name even with `entity.enabled` off, while `process_all` skips it. Accepted from the CLI agent. | Each avoids a silent wrong guess. |
| L25 | Extraction records that a node has been examined, so `htm enrich process_entities` does not resend nodes that name no entity. Assigned as an integration fix. | Otherwise every enrich run repeats one LLM call per entity-less node. |
| L26 | Not changed, for your attention: (a) `HTM.configure { c.entity.resolution = :bogus }` is accepted silently (config-file and env values are validated), the same as `week_start`; (b) `Node.mentioning("a name")` returns an empty dataset, since it takes a record or id; (c) `examples_helper.rb` sets `config.log_level` after the logger is built, so it has no effect (predates this work); (d) the curator's pair query is quadratic per type: about 0.5 s at 1,000 entities, 4.6 s at 3,000; (e) the curator does not find acronyms, nicknames, initials-only names, or uncontained misspellings below the threshold; (f) the docs agent added the missing `node_links.md` to the mkdocs nav and migrated `htm_examples` to 00015. | Outside the feature, or a design of its own. |

### After the independent review

Stage 3 result: `asgard quality` passed on the combined tree (7 pass, 2 warn with nothing introduced, 4 skip as not configured). Two read-only reviewers then examined the whole change; one confirmed bugs in the core by running them, the other exercised every acceptance criterion through Ruby, the CLI and MCP.

| # | Decision | Why |
|---|----------|-----|
| R1 | Fix all confirmed core bugs in one round: file chunks and `status: :extracted` nodes never extracted; node merges dropping or keeping stale mentions; curator merging "C"/"C++"/"C#"; "Acme Inc"/"Acme Ltd" merging through bare "Acme"; PostgreSQL `lower()` vs Ruby `downcase` failing on "İstanbul"; `first_mention("2024")` read as an entity id; names in scripts without word spacing not matching; possible merge cycle under concurrency. | Each was reproduced by the reviewer. |
| R2 | **D8 was wrong as built and is being corrected.** A mention written while B is merged into A is now stored against B's row, so `unmerge` returns everything that is B's. | The reviewer showed unmerge left B's mentions and name on A. |
| R3 | Cross-type merges are refused (reverses the foundation's "cross-type merges are allowed"). The robot merge tool only accepts the two entities of its case. | Merging a location into a person made later location mentions link to the person. |
| R4 | An extracted mention whose text is not found in the node's content is dropped. Hand-linked entities are unrestricted. | Cheap guard against entities the model invents. |
| R5 | In the hybrid boost, a single-word name shorter than 4 characters matches a query only case-sensitively. | "where did we go for lunch" boosted an entity named "Go". |
| R6 | The known-names list sent to the extractor contains only entities that active nodes mention. `forget_entity` still leaves the entity row (L15). | Stops names of forgotten entities being sent to the LLM without losing restore. |
| R7 | New `delete_entity` (API, `htm entities delete`, MCP tool) and `entities(unmentioned: true)` / `htm entities list --unmentioned`. Deleting requires that no active node mentions the entity. | A mistakenly created entity could not be listed or removed and made its name ambiguous forever. |
| R8 | CLI and MCP JSON are aligned on the CLI shape: `entity` is always `{id, name, type}`; node `entities` lists carry `id`. | The same operation returned different shapes. |
| R9 | CLI/MCP: an unknown `--option`, an unknown entity type, `forget` ids combined with `--entity`, an unwritable graph path and an invalid config value are all one-line errors. The Ruby API stays permissive about types. | Each was a silent wrong result or a backtrace. |
| R10 | Option names stay as they are: `--type` inside `htm entities`, `--entity-type` on root commands; `recall --entity` (repeatable) vs `remember --entities NAME:TYPE`. | They carry different things; the swallowed-typo problem is fixed by rejecting unknown options instead. |
| R11 | The `metadata.enrichment.entities` stamp stays visible in metadata output, as `robot_review` is. To be documented. | Follows the existing precedent. |
| R12 | Not changed, for your attention: (a) every node mentioning a query-named entity gets the same hybrid boost, so entity-only hits can outrank weaker single-source hits; (b) the consolidator and contradiction detector clear pairs whose entities differ, so two nodes naming not-yet-merged duplicates ("Alice Chen", "A. Chen") are cleared and not revisited after the entities merge; (c) a robot case that keeps failing is retried first every cycle (existing pattern for all teams); (d) entity-filtered vector recall may return fewer rows than `limit` because the filter applies after the HNSW limit; not measured; (e) the issue's "HTTP NER endpoint" extractor option is not built: the extractor is a Ruby callable, which can call HTTP itself; (f) default `fuzzy_threshold` 0.8 misses one-letter typos in short names (0.75). | Tuning or design questions better settled with real data. |

### Status when work stopped (2026-12-05 18:04 CST): usage limit reached

The fix round (R1-R11) was interrupted by the account's usage limit. **The tree is mid-fix and has not passed `asgard quality` since the fixes began.** The last full pass was at the end of stage 3, before the review.

- Surface fix agent (R7-R9: `delete_entity`, unknown options/types, JSON alignment, backtraces): stopped part-way by the limit. Its edits so far are in the tree; which fixes are complete is unknown.
- Core fix agent (R1-R6): was still running when the limit hit; treat its fixes as incomplete until verified.
- At 18:04 all Ruby files under `lib/` and `test/` parsed and RuboCop was clean on them; the test suite was not run.

### Fix round completed (2026-12-05, after the limit reset)

Both fix agents resumed and finished: all 12 core fixes and all 8 surface fixes are in, each with a regression test.

| # | Decision | Why |
|---|----------|-----|
| F1 | Mention row rule: when a name or surface text matches a merged entity's own name or alias exactly, the mention (and any new alias) is stored on that merged entity's row; fuzzy matches go to the canonical entity. | Makes `unmerge` a full undo (R2) without changing behaviour while merged, since readers use family ids. Limit: a proposition that rewrites the name to the canonical form does not inherit such a mention. |
| F2 | The curator's spelling rule ignores only case, whitespace, commas, apostrophes, hyphen-vs-space and periods after a letter or digit. A leading period (".NET") is a symbol. | "C"/"C++"/"C#" and ".NET"/"Net" must reach a robot. |
| F3 | A consolidator rewrite with extraction off keeps only the mentions whose surface text still occurs in the new wording. | Stale mentions would make `forget_entity` delete nodes that no longer name the entity. |
| F4 | `remove_entity` also removes a mention hand-linked directly on a proposition. | It cannot be told apart from an inherited one. |
| F5 | Unknown `--option`s are rejected CLI-wide. A bare word starting with a dash must now follow `--` (`htm remember -- temp was -5`). | A mistyped option silently became search text. |
| F6 | Every `htm enrich process_*` step (not only entities) exits 1 when it processed nothing and failed at least once. | They all exited 0 on total failure; no documented behaviour relied on it. |
| F7 | `delete_entity` is marked destructive in MCP and takes no `confirm`. | No API restores a deleted entity row, but it can only delete an entity nothing mentions. |
| F8 | `.reek.yml`: `HTM::EntityMemory#entities` added to the boolean-parameter exclusions for `unmentioned:`. | That list is the file's place for public API flags. Revert and the gate flags this one method. |
| F9 | Coordinator change: `htm entities rebuild` selects nodes with `not_extracted_propositions` (was `non_propositions`), and its test stub follows. | Keeps rebuild consistent with the job's new definition of a proposition (fix 1). |

Incident: the two fix agents shared a scratch file name; the core agent ran the surface agent's helper and inserted two duplicate test blocks into `test/cli_test.rb`. It removed them (verified byte-identical); the file parses and has no duplicate test names.

### Final state (2026-12-05)

Docs pass 3 brought every guide, ADR-020, `CLAUDE.md`, `CHANGELOG.md` and `README.md` in line with the fixed code, and regenerated the YARD API docs. The example ran against LM Studio (exit 0).

Final `asgard quality` on the whole tree: **all gates passed**. Tests 1838 runs, 5349 assertions, 0 failures, 0 errors, 0 skips; RuboCop 259 files clean; Reek 0; Flay 0; Flog 0 failures (102 warnings); Typos clean; Bundler Audit pass; Exhale 66 already there, 0 introduced; SCRAP 0 structure errors. ArchSpec, ERBLint, Fasterer and jscpd skip as not configured.

Known gaps left as they are (documented as measured):

| # | Gap | Note |
|---|-----|------|
| G1 | `alias_entity("A. Chen", "AC")` while "A. Chen" is merged records the alias on the canonical entity, so it stays there after unmerge. | The row rule (F1) covers mentions and aliases learned during extraction, not an explicit alias call naming a merged entity. Arguably correct (the call resolves to the canonical entity); worth a decision. |
| G2 | A consolidator node merge carries only the dropped node's mentions whose names the kept node's content contains. | Narrower than "carries the mentions"; avoids attaching entities the kept text does not name. |
| G3 | In the Ruby API only `entity`, `remove_entity` and `delete_entity` take `type:`; CLI and MCP accept a type everywhere. | Reek's data-clump limit; ambiguous names raise and ask for an id. |

Nothing is committed. Untracked `temp.txt` (a gem-name list, not created by the agents) disappeared from the repo root during the docs pass; no agent reported removing it.
2. Docs pass 3: unmerge behaviour, `delete_entity` / `--unmentioned`, cross-type merge refusal, the `metadata.enrichment.entities` stamp, chunk extraction, new error behaviour, tool count 64, CHANGELOG, ADR-020 (D8 correction).
3. `asgard doc yard`, then the full `asgard quality`.
4. Final summary for review. Nothing is committed.

### After manual testing (2026-12-05/06)

Found by running the named-entity shell scripts (then `examples/ner_cli_script_examples/`, now `examples/` in the htm-cli repository) and loading a PubMed paper with gpt-oss-20b.

| # | Decision | Why |
|---|----------|-----|
| P1 | Every robot tool ends the robot's turn once its action succeeds (RubyLLM `halt`); a refused action does not. | A curator robot merged, then called `keep_entities_separate` three times until robot_lab's `max_tool_rounds` stopped it. One case, one decision. |
| P2 | `keep_entities_separate` refuses an entity already merged; the curator's merge tool refuses a merge that joins conflicting families (`EntityCurator#mergeable!`). | The robot joined "Acme Inc" (merged into "Acme") with "Acme Ltd", which the rule path already refuses. |
| P3 | A robot that raises `RobotLab::InferenceError` is logged per case; the case stays unreviewed and the batch goes on. | The error escaped to the supervisor, which reported "Handled 0 cases" after four applied decisions. |
| P4 | The extraction prompt says the known-entity list is for spelling only and asks for every named entity (rule 6). | With a non-empty list gpt-oss-20b skipped unknown names: Bob Ruiz found in 1 of 4 runs, 6 of 6 after the change. |
| P5 | Names fold hyphen variants (non-breaking hyphen, hyphen, figure dash, en dash, minus, small and fullwidth hyphen-minus) to `-`; `-` in a name matches any of them in text. Em dash is left alone. | "scRNA-seq" and its non-breaking-hyphen spelling were two entities. An em dash separates clauses rather than joining a name. No migration: stored names keep their characters until a rebuild. |
| P6 | Frontmatter people (`entity.frontmatter_people`, default `author`, `authors`) are linked as person entities to a loaded file's first chunk, only while `entity.enabled` and `person` is a type; rebuild links them again. | Frontmatter is kept out of chunk text, so a paper's authors were never extracted. First chunk only: linking every chunk would give each author one mention per chunk (100+ per paper). Off with extraction, like every other entity write the loader makes. |
