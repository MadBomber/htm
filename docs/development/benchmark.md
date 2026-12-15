# Recall Benchmark

The recall benchmark measures how well `recall` finds what a conversation said. It stores a corpus of conversations in an empty database, one turn per memory at the time the turn was said, then asks the corpus's questions and checks the results against the turns that hold each answer. Its purpose is to show whether a change to HTM made recall better or worse, and by how much. It lives in `bench/`, is run with `asgard bench`, and is not part of the gem.

## Tiers

| Tier | What it measures | Needs | Costs |
|------|------------------|-------|-------|
| 1 | Retrieval: did recall return the turns that hold the answer, and how high | Nothing but PostgreSQL | Nothing |
| 2 | Answers: can a model answer the question from what recall returned, graded by a second model | An answer model and a judge model | Model calls |

Tier 1 runs on every change. By default it uses no model at all, so it is free, fast and deterministic: two runs of the same code over the same corpus give the same numbers.

- **Embedding:** a lexical hash embedding (`bench/lib/htm_bench/lexical_embedding.rb`). Each word is hashed (CRC32) into one of 256 dimensions. It is not a semantic embedding: two texts are close only when they share words, so "car" and "automobile" are unrelated. A tier-1 run measures HTM's pipeline and the fusion of its search sources, not the quality of semantic search. Every report says so.
- **Tags and entities:** found by the corpus's own lists (`taxonomy:` and `entities:` in the corpus), not by a model.
- **Propositions** (off by default): one per sentence.

`--embedding configured` and `--enrichment configured` use the models HTM is configured with instead. The numbers then depend on those models, and the run is no longer deterministic.

Tier 2 is turned on by giving both `--answer-model PROVIDER/MODEL` and `--judge-model PROVIDER/MODEL`. The prompts are `bench/prompts/answer.txt` and `bench/prompts/judge.txt`. The judge prompt's SHA-256 is pinned in `bench/prompts/judge.sha256`, and a tier-2 run refuses to start when the prompt no longer matches it, so a changed judge cannot pass for an unchanged one. Tier 2 has not been run yet: the choice of models and the budget are still open.

## Running it

```bash
asgard bench setup                    # once: create htm_bench and its schema
asgard bench run --label baseline     # tier 1 on the built-in corpus
asgard bench report                   # the latest run again
asgard bench report RUN_A RUN_B       # two runs side by side
asgard bench check                    # the baseline against bench/thresholds.json
```

The tasks always use the `bench` environment and the `<service>_bench` database (`htm_bench`, or `htmt139_bench` with `HTM_SERVICE__NAME=htmt139`). A run empties every table of its database, so it refuses any database whose name does not end in `_bench` or `_test`.

`asgard bench run` passes its options to `bench/bin/run`:

| Option | Default | What it does |
|--------|---------|--------------|
| `--adapter NAME` | `native` | Dataset adapter: `native` (this repository's YAML format) or `locomo` |
| `--corpus PATH` | `bench/corpus/larkspur.yml` | What the adapter reads |
| `--without-source NAMES` | none | Leave hybrid search sources out: `fulltext`, `tags`, `vector`, `entities` |
| `--propositions on\|off` | `off` | Proposition extraction |
| `--entities on\|off` | `on` | Entity extraction |
| `--embedding KIND` | `lexical` | `lexical` (no model) or `configured` |
| `--enrichment KIND` | `deterministic` | `deterministic` (no model) or `configured` |
| `--timeframe MODE` | `window` | `window`: a question that names a time ("last week") is limited to it; `bound`: the phrase is ignored |
| `--limit N` | `10` | Results asked of `recall` |
| `--cutoffs LIST` | `1,3,5,10` | The k values of recall@k |
| `--answer-model`, `--judge-model` | none | Tier 2 (give both or neither) |
| `--label TEXT` | none | Added to the run id |
| `--results-dir PATH` | `bench/results` | Where results go |
| `--check` | off | Fail when the tier-1 numbers fall below `bench/thresholds.json` |
| `--record-thresholds` | off | Record `bench/thresholds.json` from this run |
| `--margin X` | `0.02` | How far below the measured values `--record-thresholds` sets the floor |

`--without-source` sets `search.disabled_sources` (see [Configuration](../guides/configuration.md#hybrid-search-configuration)). Comparing a run without a source to the baseline shows what that source contributes.

## The protocol

1. Empty the database (TRUNCATE ... RESTART IDENTITY), so every run starts from the same state and gets the same ids.
2. Configure HTM from the run's settings. The job backend is inline, so a turn's tags, entities, embedding and propositions are all stored before the next turn is.
3. Remember every turn in order, with `occurred_at` set to the time the turn was said and the speaker in `metadata.speaker`.
4. `ANALYZE`, so the query plans do not depend on whether autovacuum has caught up yet.
5. Ask each question with `recall(strategy: :hybrid, raw: true)` as of its reference date: the timeframe ends at the end of that day, so nothing said later is visible. In `window` mode a question with a time phrase is limited to the days the phrase names, counted from the reference date, not from today.
6. Map each result back to the turn it came from (a proposition counts as its source turn), and score the ranking against the question's evidence.
7. Empty the database again.

## Metrics

- **recall@k**: the share of a question's evidence turns found in the first k results, averaged over the questions.
- **MRR**: one over the rank of the first result that is evidence (0 when none is), averaged.
- **found by**: for each search source, the share of questions where it was one of the sources that returned an evidence turn.
- **latency** (p50, p95, in milliseconds) of the `recall` call, and **tokens** returned per question.
- **accuracy** (tier 2 only): the share of answers the judge graded correct.

Questions without evidence (abstention: the conversation never said it) are not scored for recall or MRR. In tier 2 they test whether the model says it does not know.

Each metric is reported for all questions, for each kind of question, and for each subset. A corpus names a tuning subset (`tune` in larkspur) and keeps the rest held out. Tune settings on the tuning subset only, then check that the held-out numbers moved the same way. A gain on the tuning subset alone is a gain that fits these questions, not a better recall.

## Results

Each run writes `bench/results/<run id>/`:

- `result.json`: the run id, HTM version and git commit (with whether the tree had uncommitted changes), the corpus stamp (name, version, SHA-256, sizes), every setting, the models, the metrics.
- `run.log`: one JSON line per event, one per question with its ranked turn ids.

`bench/results/` is ignored by git. A run is identified by its id: `YYYYMMDD-HHMMSS-label`.

## Thresholds

`bench/thresholds.json` holds the floor for recall@k and MRR, over all questions and for each kind, recorded from a baseline run at the measured value minus a margin (0.02). `asgard bench check`, or `asgard bench run --check`, fails when a number falls below its floor. A check also fails, rather than comparing, when the corpus's SHA-256 or any recorded setting differs from the run's: numbers from a different corpus or different settings say nothing about a regression. Latency is reported but not checked, because it depends on the machine.

When a change improves recall on purpose, or changes the corpus, record the thresholds again from the new baseline and commit `bench/thresholds.json` with the change:

```bash
asgard bench run --record-thresholds --label baseline
```

## Corpora

### Larkspur (built in)

`bench/corpus/larkspur.yml`: twelve weekly meetings of a fictional survey-drone company, January to March 2026. 12 sessions, 59 turns, 36 questions, six of each kind:

| Kind | What it tests |
|------|---------------|
| `single_fact` | One turn holds the answer |
| `multi_session` | The answer is spread over turns from several sessions |
| `temporal` | The question names a time ("last week"); near-duplicate facts lie outside it |
| `knowledge_update` | A fact changed later; the latest value is the answer |
| `entity` | The question is about one person, company or thing |
| `abstention` | The conversation never said it |

Everything in it is fiction written for this benchmark. Changing it changes its SHA-256: bump `version` and record the thresholds again.

A corpus file has `name`, `version`, `description`, `tuning_subset`, `taxonomy` (tag => keywords that give a turn the tag), `entities` (name, type, aliases), `sessions` (id, date, turns with id, speaker, text and an optional time) and `questions` (id, kind, subset, reference_date, an optional time_phrase, question, answer, evidence: the turn ids that hold the answer).

### Published benchmarks

The owner's decision for #139 is to use only benchmark datasets that are free to use under non-commercial terms. Each dataset's licence is checked at its source before an adapter supports it, and no dataset is ever committed to this repository: an adapter reads a copy you download yourself.

#### LoCoMo (supported)

[LoCoMo](https://github.com/snap-research/locomo) (Maharana et al., ACL 2024, "Evaluating Very Long-Term Conversational Memory of LLM Agents"): ten long conversations between two people, each of 19 to 32 sessions over several months, with about 200 questions each.

- **Licence:** [CC BY-NC 4.0](https://github.com/snap-research/locomo/blob/main/LICENSE.txt) (Creative Commons Attribution-NonCommercial 4.0 International). **Use it for non-commercial purposes only**, and credit the authors.
- **Download** `data/locomo10.json` from the repository yourself and keep it outside this repository.
- **Run** one conversation at a time, naming it after a `#`:

```bash
asgard bench run --adapter locomo --corpus /path/to/locomo10.json#conv-26 --label locomo-conv-26
```

Without a `#` the adapter lists the conversation ids (`conv-26`, `conv-30`, `conv-41` to `conv-44`, `conv-47` to `conv-50`).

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

- The reference date of every question is the day after the last session, and no question has a time phrase. LoCoMo has no tuning subset, so only "all" is reported.
- Evidence ids are read with a pattern, because some annotations are malformed (`"D8:6; D9:17"`, `"D:11:26"`). An id that names no turn is dropped, and a question left without evidence (other than an adversarial one) is left out. The report says how many: two in `conv-26` and three in `conv-50`.
- A turn whose text repeats an earlier turn of the same conversation word for word is not stored again; evidence that names it counts the earlier turn.
- The corpus SHA-256 is that of the downloaded file plus the conversation id, so a different download does not compare with thresholds recorded from another.
- LoCoMo has no taxonomy, so the tag source finds nothing with deterministic enrichment.

#### LongMemEval (not supported)

[LongMemEval](https://github.com/xiaowu0162/LongMemEval)'s code is MIT, and [its dataset card](https://huggingface.co/datasets/xiaowu0162/longmemeval-cleaned) says MIT too. But each question's haystack is padded with sessions taken from ShareGPT and UltraChat, whose own terms have not been verified. Until they are, it has no adapter. Its shape is also different: each question has its own haystack, so one run is one question.

#### Another dataset

An adapter is any object with `load(path)` that returns a validated `HTM::Bench::Corpus`, registered with `HTM::Bench::Adapters.register(:name, adapter)` (see `bench/lib/htm_bench/adapters.rb`). Verify the dataset's licence first, and say what it is in the adapter and here.

## Numbers

Tier 1, default settings (lexical embedding, deterministic enrichment, every source, limit 10), measured when the benchmark was added.

### Larkspur

| Split | Scored | recall@1 | recall@3 | recall@5 | recall@10 | MRR |
|-------|--------|----------|----------|----------|-----------|-----|
| all | 30 of 36 | 0.5611 | 0.8667 | 0.9333 | 0.9667 | 0.7872 |
| tuning | 15 | 0.5556 | 0.9 | 0.9 | 0.9333 | 0.7889 |
| held out | 15 | 0.5667 | 0.8333 | 0.9667 | 1.0 | 0.7856 |

| Kind | recall@1 | recall@3 | recall@5 | recall@10 | MRR |
|------|----------|----------|----------|-----------|-----|
| single_fact | 0.3333 | 0.8333 | 0.8333 | 0.8333 | 0.5556 |
| multi_session | 0.3889 | 0.6667 | 0.8333 | 1.0 | 0.8667 |
| temporal | 1.0 | 1.0 | 1.0 | 1.0 | 1.0 |
| knowledge_update | 0.3333 | 0.8333 | 1.0 | 1.0 | 0.625 |
| entity | 0.75 | 1.0 | 1.0 | 1.0 | 0.8889 |

Evidence found by: fulltext 0.97, vector 0.97, tags 0.5, entities 0.5. Latency p50 about 7 ms, p95 about 11 ms; about 210 tokens returned per question; 59 turns stored in about 1.2 s.

| Ablation | recall@1 | recall@5 | recall@10 | MRR | Tokens |
|----------|----------|----------|-----------|-----|--------|
| baseline | 0.5611 | 0.9333 | 0.9667 | 0.7872 | 210 |
| `--without-source vector` | 0.5444 | 0.9167 | 0.95 | 0.7778 | 183 |
| `--propositions on` (70 memories) | 0.5611 | 0.95 | 0.9667 | 0.7928 | 202 |

### LoCoMo

All ten conversations, one run each; the pooled numbers weigh each conversation by its scored questions.

| | Questions | Scored | recall@1 | recall@3 | recall@5 | recall@10 | MRR |
|-|-----------|--------|----------|----------|----------|-----------|-----|
| pooled | 1981 | 1535 | 0.1565 | 0.2431 | 0.2826 | 0.3434 | 0.2334 |
| single_fact | | 841 | 0.1964 | 0.3022 | 0.3581 | 0.4253 | 0.2705 |
| temporal | | 320 | 0.1833 | 0.299 | 0.3182 | 0.374 | 0.2603 |
| multi_session | | 282 | 0.0385 | 0.0551 | 0.0784 | 0.1306 | 0.1329 |
| open_domain | | 92 | 0.0598 | 0.0851 | 0.0942 | 0.1413 | 0.1088 |

By conversation, recall@10 runs from 0.29 (`conv-26`, `conv-41`, `conv-50`) to 0.54 (`conv-30`). Evidence found by: fulltext 0.39, vector 0.39, entities 0.37. 5880 turns stored in 149 s in all; latency p50 20 to 34 ms; about 250 tokens per question.

These are far below larkspur's, and that is expected of tier 1. LoCoMo's questions are often worded differently from the turns that answer them, and many ask what a set of turns adds up to (multi-hop) or what follows from them (open-domain); a lexical embedding finds only shared words. Its only entities are the two speakers, who are in nearly every turn, so the entity source barely narrows anything, and it has no tags. These numbers are the floor that a semantic embedding (`--embedding configured`) and model enrichment have to raise; they are not comparable with published LoCoMo results, which grade answers (tier 2) with semantic retrieval.
