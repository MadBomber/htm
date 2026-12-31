# Recall Benchmark

The recall benchmark measures how well `recall` finds what a conversation said. It stores a corpus of conversations, LoCoMo's, in an empty database, one turn per memory at the time the turn was said, then asks the corpus's questions and checks the results against the turns that hold each answer. Its purpose is to show whether a change to HTM made recall better or worse, and by how much. It lives in `bench/`, is run with `asgard bench`, and is not part of the gem.

## Tiers

| Tier | What it measures | Needs | Costs |
|------|------------------|-------|-------|
| 1 | Retrieval: did recall return the turns that hold the answer, and how high | Nothing but PostgreSQL | Nothing |
| 2 | Answers: can a model answer the question from what recall returned, graded by a second model | An answer model and a judge model | Model calls |

Tier 1 runs on every change. By default it uses no model at all, so it is free, fast and deterministic: two runs of the same code over the same corpus give the same numbers.

- **Embedding:** a lexical hash embedding (`bench/lib/htm_bench/lexical_embedding.rb`). Each word is hashed (CRC32) into one of 256 dimensions. It is not a semantic embedding: two texts are close only when they share words, so "car" and "automobile" are unrelated. A tier-1 run measures HTM's pipeline and the fusion of its search sources, not the quality of semantic search. Every report says so.
- **Tags and entities:** found by the corpus's own lists, not by a model. For LoCoMo the entities are the two speakers and there is no taxonomy, so the tag source finds nothing.
- **Propositions** (off by default): one per sentence.

`--embedding configured` and `--enrichment configured` use the models HTM is configured with instead. The embedding is HTM's default (`text-embedding-nomic-embed-text-v1.5` in LM Studio), sent with its task prefixes; the report names them. Tags, propositions and entities use `claude_code/claude-haiku-5-5` (the `claude_code` provider runs the `claude` CLI), or the model given with `--enrichment-model PROVIDER/MODEL`. The harness sets this model itself, so HTM's config files and `HTM_TAG__MODEL`-style variables do not change it. The numbers then depend on those models, and the run is no longer deterministic. With configured enrichment the proposition extractor is given the turns said before the one being stored, in its session, as its preceding context (up to `proposition.context_limit` characters), as a caller that has the conversation would give them; HTM itself finds a preceding context only for a file chunk.

Tier 2 is turned on by `--tier2`, which answers with `claude_code/claude-sonnet-5-5` and judges with `claude_code/claude-opus-5-5`, or by giving both `--answer-model PROVIDER/MODEL` and `--judge-model PROVIDER/MODEL`. Either flag given with `--tier2` replaces that one default. The prompts are `bench/prompts/answer.txt` and `bench/prompts/judge.txt`. The judge prompt's SHA-256 is pinned in `bench/prompts/judge.sha256`, and a tier-2 run refuses to start when the prompt no longer matches it, so a changed judge cannot pass for an unchanged one. Tier 2 has not been run yet: the choice of models and the budget are still open.

## Running it

```bash
asgard bench setup                    # once: create htm_bench and its schema
asgard bench fetch                    # once: download LoCoMo to bench/data/
asgard bench run --label baseline     # tier 1 on all ten conversations
asgard bench run --conversations conv-30 --label quick   # one conversation
asgard bench report                   # the latest run again
asgard bench report RUN_A RUN_B       # two runs side by side
asgard bench diff RUN_A RUN_B         # the questions that got worse or better
asgard bench check                    # the baseline against bench/thresholds.json
asgard bench pool --label all RUN RUN # runs of different conversations as one result
```

The tasks always use the `bench` environment and the `<service>_bench` database (`htm_bench`, or `htmt139_bench` with `HTM_SERVICE__NAME=htmt139`). A run empties every table of its database, so it refuses any database whose name does not end in `_bench` or `_test`.

`asgard bench run` passes its options to `bench/bin/run`:

| Option | Default | What it does |
|--------|---------|--------------|
| `--adapter NAME` | `locomo` | Dataset adapter |
| `--corpus PATH` | the LoCoMo download | What the adapter reads; `PATH#conv-26,conv-30` names conversations |
| `--conversations LIST` | all | The LoCoMo conversations to run, e.g. `conv-26,conv-30` |
| `--without-source NAMES` | none | Leave hybrid search sources out: `fulltext`, `tags`, `vector`, `entities` |
| `--propositions on\|off` | `off` | Proposition extraction |
| `--proposition-tags MODE` | `each` | How propositions are tagged: `each`, `batch` or `inherit` (`proposition.tag_mode`) |
| `--entities on\|off` | `on` | Entity extraction |
| `--relationships on\|off` | `off` | The relationship walk (`relationships.recall_enabled`) |
| `--rerank on\|off` | `on` | The rerank stage (`rerank.enabled`) |
| `--diversity X` | `0` | `rerank.diversity`, 0 to 1 |
| `--embedding KIND` | `lexical` | `lexical` (no model) or `configured` |
| `--enrichment KIND` | `deterministic` | `deterministic` (no model) or `configured` |
| `--enrichment-model PROVIDER/MODEL` | `claude_code/claude-haiku-5-5` | Tags, propositions and entities with `--enrichment configured` |
| `--timeframe MODE` | `window` | `window`: a question the dataset gives a time phrase ("last week") is limited to it; `auto`: recall finds the phrase in the question's text (`timeframe: :auto`); `bound`: phrases are ignored |
| `--limit N` | `10` | Results asked of `recall` |
| `--cutoffs LIST` | `1,3,5,10` | The k values of recall@k |
| `--tier2` | off | Tier 2 with `claude_code/claude-sonnet-5-5` answering and `claude_code/claude-opus-5-5` judging |
| `--answer-model`, `--judge-model` | none | Tier 2 with these models (give both, or either one with `--tier2`) |
| `--label TEXT` | none | Added to the run id |
| `--results-dir PATH` | `bench/results` | Where results go |
| `--check` | off | Fail when the tier-1 numbers fall below `bench/thresholds.json` |
| `--record-thresholds` | off | Record `bench/thresholds.json` from this run |
| `--margin X` | `0.02` | How far below the measured values `--record-thresholds` sets the floor |

`--without-source` sets `search.disabled_sources` (see [Configuration](../guides/configuration.md#hybrid-search-configuration)). Comparing a run without a source to the baseline shows what that source contributes.

## The protocol

For each conversation, one at a time:

1. Empty the database (TRUNCATE ... RESTART IDENTITY), so every run starts from the same state and gets the same ids.
2. Configure HTM from the run's settings. The job backend is inline, so a turn's tags, entities, embedding and propositions are all stored before the next turn is.
3. Remember every turn in order, with `occurred_at` set to the time the turn was said and the speaker in `metadata.speaker`.
4. `ANALYZE`, so the query plans do not depend on whether autovacuum has caught up yet. The questions are asked with plain index scans off (`enable_indexscan`), so vector search reads the exact nearest neighbours: on tables this small PostgreSQL otherwise uses the approximate HNSW index for some questions and not others, from one run to the next. The benchmark does not measure what the HNSW index misses.
5. Ask each question with `recall(strategy: :hybrid, raw: true)` and `now:` set to the end of its reference date (UTC), so nothing said later is visible. In `window` mode a time phrase the dataset gives is recall's `timeframe`; HTM's own extractor resolves it, counted from `now`.
6. Map each result back to the turn it came from (a proposition counts as its source turn), and score the ranking against the question's evidence.
7. Empty the database again.

The conversations' rows are then pooled: the numbers for all questions weigh each conversation by its scored questions.

## Metrics

- **recall@k**: the share of a question's evidence turns found in the first k results, averaged over the questions.
- **MRR**: one over the rank of the first result that is evidence (0 when none is), averaged.
- **found by**: for each search source, the share of questions where it was one of the sources that returned an evidence turn.
- **latency** (p50, p95, in milliseconds) of the `recall` call, and **tokens** returned per question.
- **accuracy** (tier 2 only): the share of answers the judge graded correct.

Questions without evidence (abstention: the conversation never said it) are not scored for recall or MRR. In tier 2 they test whether the model says it does not know.

Each metric is reported for all questions, for each kind of question, and for each conversation. LoCoMo has no official tuning split and tier 1 is not tuned on it, so there is none here. If you tune settings against it, pick some conversations to tune on and judge the change by the others: a gain on the conversations you tuned on alone fits those questions, not recall.

## Results

Each run writes `bench/results/<run id>/`:

- `result.json`: the run id, HTM version and git commit (with whether the tree had uncommitted changes), the corpus stamp (name, SHA-256 of the dataset file, conversations, sizes), every setting, the models, the metrics.
- `run.log`: one JSON line per event: one per stored turn with the seconds it took, and one per question with its ranked turn ids (and, in tier 2, the answer and verdict).

While it goes, a run prints where it is: a line when each conversation's turns and questions start and end, and at most one every 30 seconds between.

```
locomo-conv-30 (1 of 1): storing 369 turns, then asking 105 questions
  turns 13/369 (3%), 5m 25s so far, about 2h 28m left for turns
```

The time left is for the current stage only, at its average pace so far.

The report says what ingest stored (nodes, propositions, nodes without an embedding, tags, entities and their links) and how long ingest and the questions took. A `Tag spread` line shows whether the tags tell memories apart: the number of distinct tags, the tag links per node, and the share of nodes that carry the most common tag. Few distinct tags with a high share mean the tag source matches nearly everything. A report of two runs has the same figures as `ingest` rows. In a run of several conversations the counts are summed, so the share is the average of the conversations', weighted by their nodes. Results recorded before these figures existed do not show them.

A table of enrichment calls gives, for each type (embedding, tag, proposition, entity), the calls made while the turns were stored, the calls per turn, the seconds per call and the total seconds. With configured enrichment a call is one model request, and a batch is one call. The deterministic stand-ins are counted the same way, so the number of calls for two `--proposition-tags` modes can be compared without a model; their seconds mean nothing. A comparison of two runs shows calls per turn and seconds per call as `ingest` rows.

The job backend is inline, so every enrichment job has finished before the first question is asked.

A run is identified by its id, the start of it, or its label. With real models a conversation takes hours, so run them one at a time (`--conversations conv-26`) and pool the results afterwards: `asgard bench pool --label all RUN RUN ...` pools the questions of runs with the same settings, data and models over different conversations, from their logs, into a result of its own. A failure then costs one conversation, not the whole run.

`bench/results/` is ignored by git. A run is identified by its id: `YYYYMMDD-HHMMSS-label`.

## Comparing two runs question by question

An average can hide a regression: recall@5 stays the same when one question loses its evidence and another finds it. `asgard bench diff RUN_A RUN_B` compares the runs one question and one evidence turn at a time, from their `run.log` files:

```bash
asgard bench run --conversations conv-30 --label baseline
asgard bench run --conversations conv-30 --without-source vector --label no-vector
asgard bench diff baseline no-vector                     # the first 5 results
asgard bench diff --k 10 --fail-on-worse previous latest # exit 1 when any question got worse
```

In that comparison recall@5 rises, from 0.4259 to 0.4321, yet three questions got worse:

```
Fell out of the first 5 (turns: 3):
question     kind         turn   rank A  rank B
conv-30/q64  single_fact  D12:1  5       -
conv-30/q67  single_fact  D13:7  3       7
conv-30/q70  single_fact  D15:1  2       6
```

It prints the settings, commits and models that differ, then every evidence turn that fell out of the first k results and every one that entered them, with its rank in each run (`-`: recall did not return it), then the counts for each kind of question.

- A question got **worse** when at least one of its evidence turns fell out, even if another entered. It got **better** when one entered and none fell out. A move within the first k is not reported.
- Questions without evidence (abstention) are counted, not compared.
- The runs must have asked the same questions, with the same evidence, of the same data, and each log must be complete; otherwise nothing is compared and the exit status is 2. More than one differing setting only gives a warning.
- With `--fail-on-worse` the exit status is 1 when any question got worse, and 0 otherwise. This is stricter than `asgard bench check`, which compares averages with a floor. A deliberate change to ranking usually costs a few questions something, so read the list before you call it a failure.

The gate depends on two runs of the same code giving the same rankings. A tier-1 run without configured models does; a run with them does not.

Nothing runs it automatically. This repository's only GitHub workflow publishes the documentation; the benchmark needs PostgreSQL with pgvector and the LoCoMo download.

### In CI

The **Benchmark** workflow (`.github/workflows/benchmark.yml`) runs tier 1 on a base and on a candidate and fails when a question got worse. Start it from the repository's Actions tab: choose the candidate's branch under "Use workflow from", and give the base (default `develop`) and, for a shorter run, some conversations. GitHub offers the button only once the file is on the default branch, `main`. Or, with the GitHub CLI:

```bash
gh workflow run benchmark.yml --ref my-branch -f base=develop -f conversations=conv-26,conv-30
```

A pull request that changes the workflow itself runs it on one conversation. LoCoMo is downloaded for each run; neither it nor the run logs are cached or uploaded, and the printed reports name questions by id only.

### Why the method and not the tool

[#159](https://github.com/MadBomber/htm/issues/159) proposed [memora-checks](https://github.com/danielfullsite/memora-checks), a Python and Node.js checker that compares a baseline and a candidate pair by pair. HTM adopted the method and not the tool:

- `run.log` already holds each question's evidence and ranking, so the comparison is a small amount of Ruby with nothing to install. The tool would add a second language runtime and a third-party dependency to a Ruby gem's development.
- By its author's description in the issue, the SDK compares one actual id with one expected id for each case. A LoCoMo question can have several evidence turns, and here each is followed on its own.
- The harness knows the corpus checksum, the settings and the number of questions, so it can refuse runs that do not compare.

The decision rests on the issue and its comments. The tool was not installed or run.

## Thresholds

`bench/thresholds.json` holds the floor for recall@k and MRR, over all questions, for each kind and for each conversation, recorded from a baseline run at the measured value minus a margin (0.02). `asgard bench check`, or `asgard bench run --check`, fails when a number falls below its floor. A check also fails, rather than comparing, when the corpus's SHA-256 or any recorded setting differs from the run's: numbers from a different corpus or different settings say nothing about a regression. Latency is reported but not checked, because it depends on the machine. A run of some conversations (`--conversations`) is checked against those conversations' floors only; the floors for all questions and each kind apply to a run of all ten.

The Minitest regression test (`test/bench/regression_test.rb`) runs `conv-30` against the test database, inside a transaction it rolls back, and checks it against its floor. It is skipped, never downloads anything, when LoCoMo has not been fetched.

When a change improves recall on purpose, or the pinned dataset changes, record the thresholds again from the new baseline and commit `bench/thresholds.json` with the change:

```bash
asgard bench run --record-thresholds --label baseline
```

## Data

The owner's decision for #139: the benchmark uses only datasets that are free to use under non-commercial terms, each one's licence checked at its source, and no benchmark data is ever committed to this repository. It is downloaded when needed.

### LoCoMo

[LoCoMo](https://github.com/snap-research/locomo) (Maharana et al., ACL 2024, "Evaluating Very Long-Term Conversational Memory of LLM Agents"): ten long conversations between two people, each of 19 to 32 sessions over several months, with about 200 questions each.

- **Licence:** [CC BY-NC 4.0](https://github.com/snap-research/locomo/blob/main/LICENSE.txt) (Creative Commons Attribution-NonCommercial 4.0 International). **Use it for non-commercial purposes only**, and credit the authors.
- **Download:** `asgard bench fetch` (`bench/bin/fetch`) downloads `data/locomo10.json` from the LoCoMo repository at a pinned commit (`cbfbc1dba6bc53d00625212a0f22d55ffee7c1fc`), checks its SHA-256 and prints the licence. A run downloads it the same way when it is missing. It goes to `bench/data/`, which git ignores and the gem leaves out, or to the directory `HTM_BENCH_DATA_DIR` names. A file with any other checksum is refused and nothing is kept.
- **Conversations:** `conv-26`, `conv-30`, `conv-41` to `conv-44`, `conv-47` to `conv-50`. Question ids are prefixed with the conversation (`conv-26/q1`), because turn ids such as `D1:3` repeat across conversations.

How the adapter maps LoCoMo (`bench/lib/htm_bench/locomo.rb`):

| LoCoMo | Corpus |
|--------|--------|
| Category 1 (multi-hop) | `multi_session` |
| Category 2 (temporal) | `temporal` |
| Category 3 (open-domain) | `open_domain` |
| Category 4 (single-hop) | `single_fact` |
| Category 5 (adversarial) | `abstention`, answer "Not mentioned in the conversation" |
| `session_N_date_time` | the session's time; its turns one minute apart |
| `dia_id` (`D1:3`) | the turn id |
| a shared photo | its caption appended to the turn: `[shares a photo: ...]` |
| the two speakers | the corpus's entities |

- The reference date of every question is the day after the last session, and the adapter gives no question a time phrase (some name a time in their text; see [Numbers](#numbers)). Each conversation is its own subset.
- Evidence ids are read with a pattern, because some annotations are malformed (`"D8:6; D9:17"`, `"D:11:26"`). An id that names no turn is dropped, and a question left without evidence (other than an adversarial one) is left out. The report says how many: two in `conv-26` and three in `conv-50`.
- A turn whose text repeats an earlier turn of the same conversation word for word is not stored again; evidence that names it counts the earlier turn.
- The corpus SHA-256 is that of the downloaded file, so thresholds recorded from one download do not compare with another.
- LoCoMo has no taxonomy, so the tag source finds nothing with deterministic enrichment.

### LongMemEval (not supported)

[LongMemEval](https://github.com/xiaowu0162/LongMemEval)'s code is MIT, and [its dataset card](https://huggingface.co/datasets/xiaowu0162/longmemeval-cleaned) says MIT too. But each question's haystack is padded with sessions taken from ShareGPT and UltraChat, whose own terms have not been verified. Until they are, it has no adapter. Its shape is also different: each question has its own haystack, so one run is one question.

### Another dataset

An adapter is any object with `load(path)` that returns an array of validated `HTM::Bench::Corpus`, registered with `HTM::Bench::Adapters.register(:name, adapter)` (see `bench/lib/htm_bench/adapters.rb`). Verify the dataset's licence first, say what it is in the adapter and here, and download it rather than commit it.

## Numbers

Tier 1, default settings (lexical embedding, deterministic enrichment, every source, limit 10), measured when the benchmark was added.

All ten LoCoMo conversations, pooled (the run that recorded `bench/thresholds.json`).

| | Questions | Scored | recall@1 | recall@3 | recall@5 | recall@10 | MRR |
|-|-----------|--------|----------|----------|----------|-----------|-----|
| all | 1981 | 1535 | 0.1565 | 0.2431 | 0.2826 | 0.3434 | 0.2334 |
| single_fact | | 841 | 0.1964 | 0.3022 | 0.3581 | 0.4253 | 0.2705 |
| temporal | | 320 | 0.1833 | 0.299 | 0.3182 | 0.374 | 0.2603 |
| multi_session | | 282 | 0.0385 | 0.0551 | 0.0784 | 0.1306 | 0.1329 |
| open_domain | | 92 | 0.0598 | 0.0851 | 0.0942 | 0.1413 | 0.1088 |

By conversation, recall@10 runs from 0.29 (`conv-26`, `conv-41`, `conv-50`) to 0.54 (`conv-30`). Evidence found by: fulltext 0.39, vector 0.39, entities 0.37 (tags never, without a taxonomy). 5880 turns stored in 149 s in all; latency p50 20 to 34 ms; about 250 tokens per question.

`--timeframe auto` lowers them: recall@10 falls from 0.3434 to 0.3327 and MRR from 0.2334 to 0.2256 (`single_fact` 0.4253 to 0.4063; `conv-30`, where no question names a time, is unchanged). HTM finds a time in 84 of the 1981 questions, mostly "recently". LoCoMo's annotators meant those relative to the session the question is about, not to the reference date, which is why the adapter gives no time phrase and the default leaves them alone. Five name a part of a month ("the last week of August 2023"). HTM reads those dates correctly, but a turn is dated when it was said, and the evidence is often said before or after the days it is about: "the first weekend of August 2023" is answered by a plan made on Friday, August 4.

These numbers are low, and that is expected of tier 1. LoCoMo's questions are often worded differently from the turns that answer them, and many ask what a set of turns adds up to (multi-hop) or what follows from them (open-domain); a lexical embedding finds only shared words. Its only entities are the two speakers, who are in nearly every turn, so the entity source barely narrows anything, and it has no tags. These numbers are the floor that a semantic embedding (`--embedding configured`) and model enrichment have to raise; they are not comparable with published LoCoMo results, which grade answers (tier 2) with semantic retrieval.

### The configured embedding, with and without its task prefixes

`conv-30` alone (81 scored questions), `--embedding configured` with deterministic enrichment, one run each. "Without" sets `embedding.document_prefix` and `embedding.query_prefix` to `""`, as HTM worked up to 0.3.0.

| Sources | Prefixes | recall@1 | recall@3 | recall@5 | recall@10 | MRR |
|---------|----------|----------|----------|----------|-----------|-----|
| all | without | 0.2963 | 0.5 | 0.5638 | 0.6687 | 0.4363 |
| all | with | 0.3827 | 0.5412 | 0.6152 | 0.7016 | 0.5091 |
| vector only | without | 0.3852 | 0.4819 | 0.5498 | 0.6691 | 0.4922 |
| vector only | with | 0.3909 | 0.5556 | 0.6173 | 0.7062 | 0.5311 |

With every source, recall@5 fell for the 11 multi-session questions (0.1061 to 0.0758) while their recall@10 rose (0.1061 to 0.1667). One conversation is a small sample.

### The relationship walk

`relationships.recall_enabled` is off by default because of these numbers. `conv-30` (81 scored questions), `--embedding configured` with deterministic enrichment, one run each. *n* is `max_neighbors_per_seed`.

| Walk | recall@1 | recall@3 | recall@5 | recall@10 | MRR |
|------|----------|----------|----------|-----------|-----|
| off | 0.3827 | 0.5412 | 0.6152 | 0.7016 | 0.5091 |
| 10 seeds, n 10, floor 0.5 | 0.0494 | 0.1173 | 0.1914 | 0.4609 | 0.1323 |
| 10 seeds, n 10, floor 0.65 | 0.0494 | 0.1173 | 0.2037 | 0.4609 | 0.1338 |
| 5 seeds, n 5, floor 0.6 (the defaults) | 0.0741 | 0.2284 | 0.43 | 0.5947 | 0.2216 |
| 3 seeds, n 3, floor 0.5 | 0.1481 | 0.3807 | 0.5473 | 0.6646 | 0.3251 |
| 1 seed, n 3, floor 0.5 | 0.2037 | 0.4918 | 0.5658 | 0.7016 | 0.3874 |
| 10 seeds, n 10, floor 0.5, `--entities off` | 0.2099 | 0.3786 | 0.463 | 0.5329 | 0.3462 |

With `--entities off` and no walk the numbers are those of the first row. Every edge is then a nearest neighbor by embedding, and recall@10 of the 11 multi-session questions rose from 0.1667 to 0.197, the only gain at that cutoff. Leaving the entity edges out of the walk instead (a trial, not a setting) gave recall@10 0.5658 and MRR 0.3375. With entities on, almost every pair of turns shares a speaker, so its edge weighs 1.0 and says nothing.

With the lexical embedding, all ten conversations and the default settings, recall@10 went from 0.3434 to 0.3432 and MRR from 0.2334 to 0.2297. The difference is small probably because few lexical similarities reach the floor of 0.6; that was not counted.

### Reranking

`conv-30`, `--embedding configured` with deterministic enrichment, one run each:

| Rerank | recall@1 | recall@3 | recall@5 | recall@10 | MRR |
|--------|----------|----------|----------|-----------|-----|
| off | 0.3827 | 0.5412 | 0.6152 | 0.7016 | 0.5091 |
| on, diversity 0 (the default) | 0.3827 | 0.5412 | 0.6152 | 0.7016 | 0.5091 |
| diversity 0.2 | 0.3827 | 0.5535 | 0.6152 | 0.7016 | 0.5129 |
| diversity 0.5 | 0.3827 | 0.5597 | 0.6399 | 0.7041 | 0.5011 |
| diversity 0.8 | 0.3827 | 0.5374 | 0.6115 | 0.6757 | 0.4962 |

All ten conversations, lexical embedding (1535 scored questions):

| Rerank | recall@1 | recall@3 | recall@5 | recall@10 | MRR |
|--------|----------|----------|----------|-----------|-----|
| off | 0.1565 | 0.2431 | 0.2826 | 0.3434 | 0.2334 |
| on, diversity 0 (the default) | 0.1565 | 0.2431 | 0.2826 | 0.3438 | 0.2335 |
| diversity 0.2 | 0.1565 | 0.2576 | 0.2903 | 0.3481 | 0.2401 |
| diversity 0.5 | 0.1565 | 0.2592 | 0.2969 | 0.3588 | 0.2437 |

LoCoMo cannot measure the adjustments: its turns are years old, unrated and nearly all stated once, so every candidate gets nearly the same factor. (The baseline itself has varied between 0.3434 and 0.3438 from run to run.) Diversity helped a little up to 0.5, but not everywhere: at 0.5 the MRR of `conv-30` fell, and so did recall@10 of the 92 open-domain questions (0.1413 to 0.1304). It is off by default because it also widens the bound within which a more relevant memory can be overtaken, and compares every pair of candidates.
