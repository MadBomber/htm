# Configuration

HTM uses [myway_config](https://github.com/madbomber/myway_config), built on the [anyway_config](https://github.com/palkan/anyway_config) gem, for flexible, layered configuration. The source of truth for the configuration schema and defaults is [`lib/htm/config/defaults.yml`](https://github.com/madbomber/htm/blob/main/lib/htm/config/defaults.yml).

## Configuration Hierarchy

HTM loads configuration from multiple sources, with later sources overriding earlier ones:

1. **Bundled defaults** (`lib/htm/config/defaults.yml`) - Gem defaults
2. **XDG user config** (`~/.config/htm/htm.yml`; on macOS also `~/Library/Application Support/htm/htm.yml`) - User-wide settings
3. **Project config** (`./config/htm.yml`, or the file `HTM_CONF` names) - Project-specific settings
4. **Local overrides** (`./config/htm.local.yml`) - Gitignored local settings
5. **Environment variables** (`HTM_*`) - Runtime overrides
6. **Programmatic** (`HTM.configure` block) - Code-level configuration

The `htm` command line can also apply a file given with `-c/--config PATH` (see below).

!!! warning "How each file is read"
    - Every config file (the **XDG user config**, the **project config** or an `HTM_CONF` file, and a **`--config` file**) applies its `defaults:` section with the current environment's section (`development:`, `test:`, ...) merged over it; a file with neither a `defaults:` nor an environment section is read as flat settings. In a file with sections, other top-level keys are ignored.
    - The **local overrides** file is read the same way, and only when `RAILS_ENV`, `RACK_ENV` or `ANYWAY_ENV` is `development` (anyway_config's `use_local_files`).

## Important Environment Variables

### Configuration Control

| Variable | Description |
|----------|-------------|
| `HTM_ENV` | Environment name (`development`, `test`, `production`). Falls back to `RAILS_ENV`, then `RACK_ENV`, then `development`. |
| `HTM_CONF` | Path to a YAML config file to load instead of `./config/htm.yml` (read by environment section). |

```bash
# Use test environment settings
export HTM_ENV=test

# Load config from a specific file
export HTM_CONF=/path/to/my/htm.yml
```

## Getting Started with Config Files

### Dump Default Configuration

Use the `htm config` command to output the bundled `defaults.yml` (a `defaults:` section plus environment sections):

```bash
# Print defaults to stdout
htm config

# Save a starting point for a --config file
htm config > htm-config.yml
```

Any `htm` command loads a config file given with `-c PATH` / `--config PATH`, e.g. `htm mcp --config htm-config.yml` (see the [Command Line reference](https://madbomber.github.io/htm-cli/)). Like every config file, it applies its `defaults:` section with the current environment's section merged over it.

### Minimal Config Files

A user-wide XDG file may use top-level keys:

```yaml
# ~/.config/htm/htm.yml
database:
  url: postgresql://user@localhost:5432/htm_development

embedding:
  provider: lms
  model: text-embedding-nomic-embed-text-v1.5

tag:
  provider: lms
  model: google/gemma-3-4b
```

A project file is read by environment, so put the same settings under the environment's key:

```yaml
# config/htm.yml
development:
  database:
    url: postgresql://user@localhost:5432/htm_development
  embedding:
    provider: lms
    model: text-embedding-nomic-embed-text-v1.5
```

### Environment-Specific Overrides

Environment sections select settings per `HTM_ENV`:

```yaml
# config/htm.yml
development:
  database:
    name: htm_development
  log_level: debug

test:
  database:
    name: htm_test
  job:
    backend: inline

production:
  database:
    pool_size: 25
    sslmode: require
  telemetry_enabled: true
```

In any config file you can also share settings across environments in a `defaults:` section.

## Configuration Sections

### Database Configuration

Access: `HTM.config.database.host`, `HTM.config.database.port`, etc.

```yaml
database:
  url: ~                    # Full connection URL (overrides individual settings)
  host: localhost
  port: 5432
  name: ~
  user: ~
  password: ~
  pool_size: 10             # connections in the process-wide pool
  timeout: 5000             # ms to wait for a free pooled connection
  statement_timeout: 30000  # ms before PostgreSQL cancels a query
  hnsw_ef_search: 200       # 1..1000; higher finds more of the nearest memories, slower
  sslmode: prefer
```

**Environment variables:**
```bash
HTM_DATABASE__URL=postgresql://user:pass@localhost:5432/htm_development
HTM_DATABASE__HOST=localhost
HTM_DATABASE__PORT=5432
HTM_DATABASE__NAME=htm_development
HTM_DATABASE__USER=postgres
HTM_DATABASE__PASSWORD=secret
HTM_DATABASE__POOL_SIZE=10
HTM_DATABASE__STATEMENT_TIMEOUT=30000
HTM_DATABASE__HNSW_EF_SEARCH=200
```

The pool is shared by every `HTM` instance in the process; `HTM.new` takes no pool or timeout arguments. Database names must follow the `{service}_{environment}` [naming convention](../database/naming-convention.md).

### Embedding Configuration

Access: `HTM.config.embedding.provider`, `HTM.config.embedding.model`, etc.

```yaml
embedding:
  provider: lms             # LLM provider for embeddings
  model: text-embedding-nomic-embed-text-v1.5
  dimensions: 768           # Vector dimensions
  timeout: 120              # Request timeout (seconds)
  max_dimension: 2000       # Size of the sparsevec column
  document_prefix: ~        # Put before stored text; ~ = what the model needs
  query_prefix: ~           # Put before a query; ~ = what the model needs
```

Embeddings are stored as `sparsevec(2000)` without padding. The HNSW index accepts at most 1,000 non-zero values, so models with more than 1,000 dimensions (such as OpenAI's 1536-dimension `text-embedding-3-small`) are rejected; use a model of 1,000 dimensions or fewer (for example `text-embedding-nomic-embed-text-v1.5` at 768, or Gemini `text-embedding-004`). `claude_code`, `codex`, `copilot`, `apfel` and `anthropic` provide no embeddings.

**Environment variables:**
```bash
HTM_EMBEDDING__PROVIDER=gemini
HTM_EMBEDDING__MODEL=text-embedding-004
HTM_EMBEDDING__DIMENSIONS=768
HTM_EMBEDDING__TIMEOUT=120
```

#### Task prefixes

Some embedding models are trained to be told whether they read a stored document or a query, by a short text put before it. HTM embeds what it stores as a *document* and what `recall` searches for as a *query*:

| Model | `document_prefix` | `query_prefix` | How |
|-------|-------------------|----------------|-----|
| any `nomic-embed-text` (the default model) | `"search_document: "` | `"search_query: "` | Automatic while both are unset |
| E5 family | `"passage: "` | `"query: "` | Set them |
| BGE (English, v1.5) | `""` | `"Represent this sentence for searching relevant passages: "` | Set `query_prefix` |
| other models | none | none | See the model's documentation |

```yaml
embedding:
  provider: lms
  model: text-embedding-e5-base-v2
  document_prefix: "passage: "   # quote it: the trailing space counts
  query_prefix: "query: "
```

- Each setting stands alone: an unset one takes the prefix the model is known to need, and `""` sends none.
- Changing `embedding.model` to a model HTM does not know drops the nomic prefixes with it.
- A custom `embedding_generator` gets the bare text unless you set the prefixes, because HTM cannot tell which model it calls. If yours calls nomic, set both.
- The prefix goes to the model only. It is not stored in the memory, not counted in `token_count`, and does not count against the 1,000,000-byte content limit. It does use a few tokens of the model's own input limit.

!!! warning "Rebuild the embeddings after changing the model or `document_prefix`"
    Vectors made with different models or document prefixes are not comparable, and HTM up to 0.3.0 sent no prefix. **A database filled with the default nomic model before the prefixes existed needs one rebuild:**

    ```bash
    htm db rebuild_embeddings    # embeds every active memory again, then rebuilds the relationships
    ```

    Until then vector search still answers, but compares prefixed queries with unprefixed memories. To put the rebuild off, set both prefixes to `""`, which is the old behaviour.

    Each embedding records its model and prefix in `metadata.enrichment.embedding`. The first vector or hybrid search of a process looks at the 1,000 oldest embedded memories and logs one warning when any was made another way. `HTM::EmbeddingProfile.stale.count` counts them all. Changing only `query_prefix` needs no rebuild. A forgotten memory is not rebuilt; restored later, it is counted as stale. Two custom generators are both recorded as `custom`, so a change from one to another is not noticed.

### Tag Extraction Configuration

Access: `HTM.config.tag.provider`, `HTM.config.tag.model`, etc.

```yaml
tag:
  provider: lms
  model: google/gemma-3-4b
  timeout: 180
  max_depth: 4              # Maximum tag hierarchy depth (not for vocabulary terms)
  max_sample_share: 0.2     # A tag on more than this share of memories is not shown to the
                            # model as one to reuse (1.0 = no limit); see the tags guide
  reserved_prefixes: []     # Tags the application owns, which models and robot teams leave alone;
                            # see the tags guide
  mode: free                # free, controlled or mixed: whether tags come from a vocabulary
  candidate_limit: 25       # Most vocabulary terms offered to the model for one memory

  # Prompt templates (use %{placeholder} for interpolation)
  system_prompt: |
    You are a taxonomy classifier...

  user_prompt_template: |
    Extract classification tags for this text...
    TEXT: %{text}
    ...

  taxonomy_context_existing: "Existing taxonomy paths: %{sample_tags}..."
  taxonomy_context_empty: "This is a new taxonomy..."

  controlled_prompt_template: |   # mode controlled; %{candidates} and %{text}
    Choose the subject headings that fit this text...
  mixed_context: "Headings of a controlled vocabulary..."   # mode mixed; %{candidates}
```

`controlled` and `mixed` need an active domain profile with a `tag_vocabulary`; see [Tagging from a Published Vocabulary](tags.md#tagging-from-a-published-vocabulary).

**Environment variables:**
```bash
HTM_TAG__PROVIDER=openai
HTM_TAG__MODEL=gpt-4o-mini
HTM_TAG__TIMEOUT=180
HTM_TAG__MAX_DEPTH=4
HTM_TAG__MAX_SAMPLE_SHARE=0.2
HTM_TAG__MODE=controlled
HTM_TAG__CANDIDATE_LIMIT=25
```

### Proposition Extraction Configuration

Access: `HTM.config.proposition.provider`, `HTM.config.proposition.enabled`, etc.

```yaml
proposition:
  provider: lms
  model: google/gemma-3-4b
  timeout: 180
  enabled: true             # Extract atomic propositions from new memories
  min_length: 10            # Shortest proposition kept (characters)
  max_length: 1000          # Longest proposition kept (characters)
  min_words: 5              # Fewest words in a kept proposition
  context_limit: 1000       # Characters of preceding context shown to the extractor (0 = none)
  existing_limit: 0         # Nearest stored propositions shown to the extractor (0 = off;
                            # above 0, each extraction costs one vector query)
  tag_mode: :each           # How propositions are tagged: each (one call per proposition),
                            # batch (one call for all of a memory's) or inherit (the memory's tags)
  batch_embeddings: true    # Embed a memory's propositions with one request when the generator can

  system_prompt: |
    You are an atomic fact extraction system...

  user_prompt_template: |
    Extract ATOMIC factual propositions...
    OBSERVED ON: %{observed_on}
    SPEAKER: %{speaker}
    PRECEDING CONTEXT (for resolving references only):
    %{preceding_context}
    EXISTING PROPOSITIONS (already stored):
    %{existing}
    TEXT: %{text}
    ...
```

A template may leave out any placeholder: one with only `%{text}` works. See [Context for the Extractor](propositions.md#context-for-the-extractor) for what each holds.

**Environment variables:**
```bash
HTM_PROPOSITION__ENABLED=false
HTM_PROPOSITION__PROVIDER=openai
HTM_PROPOSITION__MODEL=gpt-4o-mini
HTM_PROPOSITION__CONTEXT_LIMIT=2000
HTM_PROPOSITION__EXISTING_LIMIT=5
HTM_PROPOSITION__TAG_MODE=batch
HTM_PROPOSITION__BATCH_EMBEDDINGS=false
```

### Domain Profiles

Access: `HTM.config.domain_profiles`, `HTM.config.domain_namespaces`, `HTM.config.domain_path`

```yaml
domain:
  profiles: [general]       # Active domain profiles, merged; the entity types come from them
  namespaces: {}            # Profiles for one namespace: { down-syndrome: [biomedical] }
  path: ~                   # A directory with profiles of your own (NAME.yml)
```

**Environment variables:**
```bash
HTM_DOMAIN__PROFILES=genetics,general
HTM_DOMAIN__PATH=config/domains
```

See [Domain Profiles](domains.md).

### Entity Extraction Configuration

Access: `HTM.config.extract_entities`, `HTM.config.entity_types`, `HTM.config.entity_resolution`, etc.

```yaml
entity:
  enabled: false            # Find the named entities new memories mention (one more LLM call each)
  provider: ~               # Defaults to tag.provider
  model: ~                  # Defaults to tag.model
  timeout: 180
  types: ~                  # None: the types of the active domain profiles; a list takes their place
  custom_types: ~           # Your own types, appended to those
  min_confidence: 0.5       # Rated mentions below this are dropped; unrated ones are kept
  resolution: exact         # exact, fuzzy or auto: how a name is matched to a known entity
  fuzzy_threshold: 0.8      # pg_trgm similarity for fuzzy and auto
  context_limit: 20         # Known entity names per type shown to the extractor
  max_name_length: 200      # Longer names are dropped
  frontmatter_people: [author, authors]  # Frontmatter keys naming people linked to a file's first chunk
  rarity_weighting: true    # Hybrid search weighs a named entity by how rare it is (false: every entity counts the same)

  system_prompt: |
    You are a named entity recognition system...

  user_prompt_template: |
    Find the NAMED ENTITIES in the following text.
    ENTITY TYPES (use only these): %{types}
    %{entity_context}
    TEXT: %{text}
    ...
```

The section also holds `context_existing` and `context_empty` (the known-entity part of the prompt), `described_types` (added after the type names for the types a [domain profile](domains.md) explains), `disambiguation_system_prompt` and `disambiguation_prompt_template` (asked with `resolution: auto` when a name is similar to several entities), and `tag_prompt_note` (a line added to the tag prompt while extraction is enabled). `htm config` prints them all.

**Environment variables:**
```bash
HTM_ENTITY__ENABLED=true
HTM_ENTITY__MODEL=openai/gpt-oss-20b
HTM_ENTITY__CUSTOM_TYPES=project,repository
HTM_ENTITY__RESOLUTION=fuzzy
```

See [Named Entities](entities.md).

### Chunking Configuration

Access: `HTM.config.chunking.chunk_size`, `HTM.config.chunking.chunk_overlap`

```yaml
chunking:
  chunk_size: 1024          # Characters per chunk
  chunk_overlap: 64         # Overlap between chunks
```

**Environment variables:**
```bash
HTM_CHUNKING__CHUNK_SIZE=512
HTM_CHUNKING__CHUNK_OVERLAP=50
```

### Job Backend Configuration

Access: `HTM.config.job.backend`

```yaml
job:
  backend: :fiber           # fiber (default), inline, thread, sidekiq, active_job
```

**Environment variables:**
```bash
HTM_JOB__BACKEND=sidekiq
```

| Backend | Behavior | Use Case |
|---------|----------|----------|
| `fiber` | Fiber-based concurrency (async gem); in the background only inside an `Async` reactor, otherwise the caller waits for the job | Default |
| `~` (nil) | Auto-detect (inline in test, else active_job, sidekiq, fiber) | Opt-in |
| `inline` | Synchronous | Testing |
| `thread` | Background threads | Development |
| `sidekiq` | Sidekiq workers | Production |
| `active_job` | Rails ActiveJob | Rails apps |

`sidekiq` and `active_job` retry a job that failed for a temporary reason. See [When a job fails](adding-memories.md#when-a-job-fails).

```yaml
job:
  permanent_failures: :log  # :log (the job ends normally) or :fail (the queue records a failed job)
```

Either way the failure is [recorded on the node](adding-memories.md#failed-steps).

### Event Time Configuration

Access: `HTM.config.infer_event_time`

```yaml
event_time:
  infer: true   # read times the content states ("yesterday", "March 3, 2025") into occurred_at
```

See [Event Time](event-time.md).

### Write Gate Configuration

Access: `HTM.config.write_gate_mode`, `write_gate_noise_threshold`, `write_gate_ignore_patterns` (as `Regexp`s), `write_gate_check_files`

```yaml
write_gate:
  mode: :off             # :off, :warn (store, log and stamp) or :strict (raise HTM::RejectedError)
  noise_threshold: 0.7   # noise score at which content is flagged
  ignore_patterns: []    # regular expressions; content matching one is flagged
  check_files: true      # with the gate on, check loaded files for secrets (never for noise)
```

Write the mode as a symbol or in quotes: a bare `off` is YAML for `false` (read as off all the same). See [Write Gate and Hygiene](write-gate.md).

### Near-Duplicate Merge Configuration

Access: `HTM.config.dedup_enabled`, `HTM.config.dedup_max_distance`

```yaml
dedup:
  enabled: false       # merge a new node with a near duplicate when its embedding is stored
  max_distance: 0.05   # cosine distance (0 to 1) at or below which two memories are one
```

Off by default: `max_distance` has not been measured against an embedding model yet. Exact repeats are counted in `restated_count` whatever this is set to. See [Restatements and near duplicates](adding-memories.md#restatements-and-near-duplicates).

### Profile Configuration

Access: `HTM.config.profile_max_entries`, `HTM.config.profile_max_entry_length`

```yaml
profile:
  max_entries: 40          # entries per profile; a full profile takes no new entry
  max_entry_length: 200    # characters per entry
```

Both are checked on every profile write, and both must be positive whole numbers. Lowering `max_entries` changes nothing stored: the entries past the new limit are left out of contexts until some are removed. See [Entity Profiles](profiles.md).

### Circuit Breaker Configuration

Access: `HTM.config.circuit_breaker.failure_threshold`, etc.

```yaml
circuit_breaker:
  failure_threshold: 5      # Failures before circuit opens
  reset_timeout: 60         # Seconds before half-open state
  half_open_max_calls: 3    # Successes needed to close
```

`reset_timeout` also sets how long the `sidekiq` and `active_job` backends wait before they retry a failed job: this many seconds plus 5 the first time, twice as long each time after.

### Relevance Scoring Configuration

Access: `HTM.config.relevance.semantic_weight`, etc.

```yaml
relevance:
  semantic_weight: 0.5      # Vector similarity weight
  tag_weight: 0.3           # Tag overlap weight
  recency_weight: 0.1       # Temporal freshness weight
  access_weight: 0.05       # Access frequency weight (how often it was recalled)
  restated_weight: 0.05     # Restatement weight (how often it was stated, restated_count)
  recency_half_life_hours: 168.0  # Decay constant (1 week): recency = exp(-age / this), 0.37 at 1 week
```

The five weights must sum to 1.0; config files and environment variables that break this fail when the configuration loads. These weights score `recall(..., with_relevance: true)`.

### Hybrid Search Configuration

Access: `HTM.config.search.disabled_sources`

```yaml
search:
  disabled_sources: []    # Sources left out of the fusion: fulltext, tags, vector, entities, relationships
```

Empty by default: every source takes part (`relationships` only when it is [turned on](#relationship-configuration)) in the Reciprocal Rank Fusion. A disabled source is not queried and adds nothing to the fused ranking; with `vector` disabled the query is not embedded and the relationship walk has nothing to start from, and with `tags` disabled no tags are extracted from it. It is meant for measuring what one source contributes (the [recall benchmark](../development/benchmark.md) uses it for `--without-source`), not for production. Names are case-insensitive; a name that is not a source is ignored.

**Environment variables:**
```bash
HTM_SEARCH__DISABLED_SOURCES=tags,entities
```

### Rerank Configuration

Access: `HTM.config.rerank.enabled`, `HTM.config.rerank.max_adjustment`, etc.

```yaml
rerank:
  enabled: true           # Rerank hybrid search's fused candidates; recall(rerank: false) skips it once
  candidates: 50          # Fused candidates considered, 1 to 200 (at least the recall's limit)
  max_adjustment: 0.1     # The one bound on recency, restatement and confidence together
  recency_weight: 0.5     # The three weights are relative to each other
  restated_weight: 0.25
  confidence_weight: 0.25
  diversity: 0.0          # 0 (off) to 1: how much a memory loses for being close to one already chosen
```

What each setting does, and what the stage can and cannot change, is in [Search Strategies](search-strategies.md#reranking). Recency falls off with `relevance.recency_half_life_hours`. A model of your own that scores the candidates is set in Ruby with [`config.reranker`](#custom-llm-functions).

**Environment variables:**
```bash
HTM_RERANK__ENABLED=false
HTM_RERANK__DIVERSITY=0.5
```

### Relationship Configuration

Access: `HTM.config.relationships.recall_enabled`, `HTM.config.relationships.max_neighbors`, etc.

```yaml
relationships:
  # The edges GenerateRelationshipsJob writes
  max_neighbors: 10           # Nearest neighbors by embedding linked to each node
  min_similarity: 0.7         # Cosine similarity a neighbor needs to be linked

  # Following them in hybrid search
  recall_enabled: false       # The relationship walk
  seed_limit: 5               # Best vector matches the walk starts from
  seed_min_similarity: 0.6    # Cosine similarity to the query a seed needs
  max_neighbors_per_seed: 5   # Heaviest edges followed from each seed
```

The walk is described in [Search Strategies](search-strategies.md#the-relationship-walk). It is off by default because no [benchmark run](../development/benchmark.md#the-relationship-walk) made so far had better overall numbers with it, and most had clearly worse ones.

Similarities depend on the embedding model: with the default model, the best match of a LoCoMo question had a similarity between 0.63 and 0.83. Choose `seed_min_similarity` for yours. The two limits must be 1 or more, and the similarity between 0 and 1.

**Environment variables:**
```bash
HTM_RELATIONSHIPS__RECALL_ENABLED=true
HTM_RELATIONSHIPS__SEED_LIMIT=3
```

### Recall Log Configuration

Access: `HTM.config.recall_log.enabled`, `HTM.config.recall_log.max_rows`, etc.

```yaml
recall_log:
  enabled: false          # Log every recall: query, filters, robot, returned node ids and scores (no content)
  max_rows: 10000         # Newest rows kept (0: no row limit)
  max_age_days: 90        # Days a row is kept (0: no age limit)
  prune_every: 100        # Logged recalls between two prunings (0: never prune automatically)
```

Off by default; while off, `recall` makes no write and no extra query. See [The Recall Log](recalling-memories.md#the-recall-log).

**Environment variables:**
```bash
HTM_RECALL_LOG__ENABLED=true
HTM_RECALL_LOG__MAX_ROWS=50000
HTM_RECALL_LOG__MAX_AGE_DAYS=30
```

### Provider Credentials

Access: `HTM.config.providers.openai.api_key`, etc.

Supported values for `embedding.provider`, `tag.provider` and `proposition.provider`:
`lms` (LM Studio, default), `openai`, `anthropic`, `gemini`, `azure`, `apfel`, `claude_code`, `codex`, `copilot`, `huggingface`, `openrouter`, `bedrock`, `deepseek`.

- `lms`, `apfel`, `claude_code`, `codex` and `copilot` come from the ruby_llm-providers-* gems. They are dependencies of htm and are loaded automatically; no extra `require` is needed.
- `claude_code`, `codex` and `copilot` drive the corresponding CLI tools and are chat-only: use them for `tag` and `proposition`, not `embedding`.
- `apfel` serves Apple's on-device Foundation Models and is also chat-only.

```yaml
providers:
  openai:
    api_key: ~
    organization: ~
    project: ~

  anthropic:
    api_key: ~

  gemini:
    api_key: ~

  azure:
    api_key: ~
    endpoint: ~
    api_version: '2024-02-01'

  lms:                      # LM Studio (default local provider)
    url: http://localhost:1234/v1
    api_key: ~              # only if the server requires one

  apfel:                    # Apple on-device Foundation Models (chat only)
    url: ~

  huggingface:
    api_key: ~

  openrouter:
    api_key: ~

  bedrock:
    access_key: ~
    secret_key: ~
    region: us-east-1

  deepseek:
    api_key: ~
```

### Robot Teams Configuration

Access: `HTM.config.robots.batch_size`, `HTM.config.robots.consolidator.max_distance`, etc.

```yaml
robots:
  provider: ~               # Defaults to tag.provider; the model must support tool calls
  model: ~                  # Defaults to tag.model
  teams: tag_curator,consolidator,contradiction_detector,archivist,entity_curator,profile_keeper
  batch_size: 5             # Cases per team per cycle
  idle_seconds: 60          # Pause after a cycle that found nothing to do

  tag_curator:
    min_similarity: 0.6     # pg_trgm similarity of two tag names
  consolidator:
    max_distance: 0.08      # Cosine distance at or below which two memories may be duplicates
  contradiction_detector:
    max_distance: 0.25      # Neighbors between consolidator.max_distance and this may conflict
  archivist:
    cold_after_days: 90     # Not accessed for this long...
    max_access_count: 1     # ...used at most this often...
    max_restated_count: 1   # ...and stated at most this often
    min_group: 3            # Memories needed under one tag before a digest is written
    max_group: 12           # Most memories in one digest
  entity_curator:
    min_similarity: 0.6     # pg_trgm similarity of two entities' names or aliases (same type); contained names are compared whatever it is
```

See [Robot Teams](robot-teams.md).

### General Settings

```yaml
namespace: default          # Where memory is read and written when HTM.new is given no namespace:
week_start: sunday          # First day of "this week" (sunday or monday)
connection_timeout: 60      # General connection timeout
telemetry_enabled: false    # Enable OpenTelemetry metrics
log_level: info             # Logging level

service:
  name: htm                 # Service identifier
```

## Complete Environment Variables Reference

### Configuration Control

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_ENV` | Environment name | `development` |
| `HTM_CONF` | Custom config file path | - |

### Database

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_DATABASE__URL` | Full PostgreSQL connection URL | - |
| `HTM_DATABASE__HOST` | Database host | `localhost` |
| `HTM_DATABASE__PORT` | Database port | `5432` |
| `HTM_DATABASE__NAME` | Database name | - |
| `HTM_DATABASE__USER` | Database user | - |
| `HTM_DATABASE__PASSWORD` | Database password | - |
| `HTM_DATABASE__POOL_SIZE` | Connection pool size | `10` |
| `HTM_DATABASE__TIMEOUT` | Wait for a free pooled connection (ms) | `5000` |
| `HTM_DATABASE__STATEMENT_TIMEOUT` | Query timeout on every pooled connection (ms) | `30000` |
| `HTM_DATABASE__HNSW_EF_SEARCH` | Candidates a vector search looks at, 1 to 1000 | `200` |
| `HTM_DATABASE__SSLMODE` | SSL mode | `prefer` |

### Embedding

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_EMBEDDING__PROVIDER` | LLM provider | `lms` |
| `HTM_EMBEDDING__MODEL` | Model name | `text-embedding-nomic-embed-text-v1.5` |
| `HTM_EMBEDDING__DIMENSIONS` | Vector dimensions | `768` |
| `HTM_EMBEDDING__TIMEOUT` | Timeout (seconds) | `120` |
| `HTM_EMBEDDING__MAX_DIMENSION` | Max dimensions | `2000` |
| `HTM_EMBEDDING__DOCUMENT_PREFIX` | Text put before stored text; empty for none | what the model needs |
| `HTM_EMBEDDING__QUERY_PREFIX` | Text put before a query; empty for none | what the model needs |

### Tag Extraction

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_TAG__PROVIDER` | LLM provider | `lms` |
| `HTM_TAG__MODEL` | Model name | `google/gemma-3-4b` |
| `HTM_TAG__TIMEOUT` | Timeout (seconds) | `180` |
| `HTM_TAG__MAX_DEPTH` | Max hierarchy depth | `4` |
| `HTM_TAG__MAX_SAMPLE_SHARE` | Largest share of memories a tag may be on and still be shown to the model as one to reuse | `0.2` |

### Proposition Extraction

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_PROPOSITION__ENABLED` | Enable extraction | `true` |
| `HTM_PROPOSITION__PROVIDER` | LLM provider | `lms` |
| `HTM_PROPOSITION__MODEL` | Model name | `google/gemma-3-4b` |
| `HTM_PROPOSITION__TIMEOUT` | Timeout (seconds) | `180` |
| `HTM_PROPOSITION__MIN_LENGTH` | Shortest proposition kept (characters) | `10` |
| `HTM_PROPOSITION__MAX_LENGTH` | Longest proposition kept (characters) | `1000` |
| `HTM_PROPOSITION__MIN_WORDS` | Fewest words in a kept proposition | `5` |
| `HTM_PROPOSITION__CONTEXT_LIMIT` | Characters of preceding context shown to the extractor (`0` = none) | `1000` |
| `HTM_PROPOSITION__EXISTING_LIMIT` | Nearest stored propositions shown to the extractor (`0` = off) | `0` |
| `HTM_PROPOSITION__TAG_MODE` | How propositions are tagged: `each`, `batch` or `inherit` (see [Propositions](propositions.md#embeddings-and-tags-of-propositions)) | `each` |
| `HTM_PROPOSITION__BATCH_EMBEDDINGS` | Embed a memory's propositions with one request when the generator can | `true` |

### Domain Profiles

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_DOMAIN__PROFILES` | Active domain profiles (comma-separated) | `general` |
| `HTM_DOMAIN__PATH` | Directory with your own profiles | none |

### Entity Extraction

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_ENTITY__ENABLED` | Enable extraction | `false` |
| `HTM_ENTITY__PROVIDER` | LLM provider | tag provider |
| `HTM_ENTITY__MODEL` | Model name | tag model |
| `HTM_ENTITY__TIMEOUT` | Timeout (seconds) | `180` |
| `HTM_ENTITY__TYPES` | Entity types (comma-separated), in place of the domain profiles' types | none |
| `HTM_ENTITY__CUSTOM_TYPES` | Extra types (comma-separated) | none |
| `HTM_ENTITY__MIN_CONFIDENCE` | Lowest rated confidence kept | `0.5` |
| `HTM_ENTITY__RESOLUTION` | `exact`, `fuzzy` or `auto` | `exact` |
| `HTM_ENTITY__FUZZY_THRESHOLD` | pg_trgm similarity for `fuzzy`/`auto` | `0.8` |
| `HTM_ENTITY__CONTEXT_LIMIT` | Known names per type in the prompt | `20` |
| `HTM_ENTITY__MAX_NAME_LENGTH` | Longest name kept (characters) | `200` |
| `HTM_ENTITY__FRONTMATTER_PEOPLE` | Frontmatter keys naming people (comma-separated; empty turns it off) | `author,authors` |
| `HTM_ENTITY__RARITY_WEIGHTING` | Weigh named entities by rarity in hybrid search | `true` |

### Chunking

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_CHUNKING__CHUNK_SIZE` | Characters per chunk | `1024` |
| `HTM_CHUNKING__CHUNK_OVERLAP` | Overlap characters | `64` |

### Job Processing

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_JOB__BACKEND` | Job backend | `fiber` |

### Event Time

| Variable | Default | Description |
|----------|---------|-------------|
| `HTM_EVENT_TIME__INFER` | `true` | Infer `occurred_at` from times the content states |

### Write Gate

| Variable | Default | Description |
|----------|---------|-------------|
| `HTM_WRITE_GATE__MODE` | `off` | `off`, `warn` or `strict` |
| `HTM_WRITE_GATE__NOISE_THRESHOLD` | `0.7` | Noise score at which content is flagged |
| `HTM_WRITE_GATE__IGNORE_PATTERNS` | none | One regular expression (use a config file for several) |
| `HTM_WRITE_GATE__CHECK_FILES` | `true` | Check loaded files for secrets when the gate is on |

### Near-Duplicate Merge

| Variable | Default | Description |
|----------|---------|-------------|
| `HTM_DEDUP__ENABLED` | `false` | Merge near duplicates when their embeddings are stored |
| `HTM_DEDUP__MAX_DISTANCE` | `0.05` | Cosine distance at or below which two memories are one |

### Relationship Edges

| Variable | Default | Description |
|----------|---------|-------------|
| `HTM_RELATIONSHIPS__MAX_NEIGHBORS` | `10` | Nearest neighbors by embedding linked to each node |
| `HTM_RELATIONSHIPS__MIN_SIMILARITY` | `0.7` | Cosine similarity a neighbor needs to be linked |

### Profiles

| Variable | Default | Description |
|----------|---------|-------------|
| `HTM_PROFILE__MAX_ENTRIES` | `40` | Entries per profile |
| `HTM_PROFILE__MAX_ENTRY_LENGTH` | `200` | Characters per entry |

### Circuit Breaker

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_CIRCUIT_BREAKER__FAILURE_THRESHOLD` | Failures before open | `5` |
| `HTM_CIRCUIT_BREAKER__RESET_TIMEOUT` | Seconds to half-open | `60` |
| `HTM_CIRCUIT_BREAKER__HALF_OPEN_MAX_CALLS` | Successes to close | `3` |

### Relevance Scoring

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_RELEVANCE__SEMANTIC_WEIGHT` | Vector similarity weight | `0.5` |
| `HTM_RELEVANCE__TAG_WEIGHT` | Tag overlap weight | `0.3` |
| `HTM_RELEVANCE__RECENCY_WEIGHT` | Freshness weight | `0.1` |
| `HTM_RELEVANCE__ACCESS_WEIGHT` | Access frequency weight | `0.05` |
| `HTM_RELEVANCE__RESTATED_WEIGHT` | Restatement weight | `0.05` |
| `HTM_RELEVANCE__RECENCY_HALF_LIFE_HOURS` | Decay constant in hours: recency is `exp(-age / this)` | `168.0` |

### Hybrid Search

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_SEARCH__DISABLED_SOURCES` | Sources left out of the fusion (comma-separated) | empty |

### Recall Log

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_RECALL_LOG__ENABLED` | Log every recall | `false` |
| `HTM_RECALL_LOG__MAX_ROWS` | Newest rows kept (`0`: no limit) | `10000` |
| `HTM_RECALL_LOG__MAX_AGE_DAYS` | Days a row is kept (`0`: no limit) | `90` |
| `HTM_RECALL_LOG__PRUNE_EVERY` | Logged recalls between two prunings | `100` |

### Robot Teams

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_ROBOTS__PROVIDER` | LLM provider for the teams | tag provider |
| `HTM_ROBOTS__MODEL` | Model (must support tool calls) | tag model |
| `HTM_ROBOTS__TEAMS` | Teams to run | `tag_curator,consolidator,contradiction_detector,archivist,entity_curator,profile_keeper` |
| `HTM_ROBOTS__TAG_CURATOR__MIN_SIMILARITY` | Name similarity at which two tags are compared | `0.6` |
| `HTM_ROBOTS__CONSOLIDATOR__MAX_DISTANCE` | Cosine distance at or below which two memories may be duplicates | `0.08` |
| `HTM_ROBOTS__CONTRADICTION_DETECTOR__MAX_DISTANCE` | Largest cosine distance at which two memories may conflict | `0.25` |
| `HTM_ROBOTS__ARCHIVIST__COLD_AFTER_DAYS` | Days without access before a memory is cold | `90` |
| `HTM_ROBOTS__ARCHIVIST__MAX_ACCESS_COUNT` | Most recalls of a cold memory | `1` |
| `HTM_ROBOTS__ARCHIVIST__MAX_RESTATED_COUNT` | Most statements of a cold memory | `1` |
| `HTM_ROBOTS__ARCHIVIST__MIN_GROUP` | Memories needed under one tag for a digest | `3` |
| `HTM_ROBOTS__ARCHIVIST__MAX_GROUP` | Most memories in one digest | `12` |
| `HTM_ROBOTS__ENTITY_CURATOR__MIN_SIMILARITY` | Name similarity at which two entities are compared (a name contained in another is compared regardless) | `0.6` |
| `HTM_ROBOTS__BATCH_SIZE` | Cases per team per cycle | `5` |
| `HTM_ROBOTS__IDLE_SECONDS` | Pause after an idle cycle | `60` |

### General

| Variable | Description | Default |
|----------|-------------|---------|
| `HTM_NAMESPACE` | [Namespace](namespaces.md) of an `HTM.new` that is given none | `default` |
| `HTM_WEEK_START` | Week start day | `sunday` |
| `HTM_CONNECTION_TIMEOUT` | Connection timeout | `60` |
| `HTM_TELEMETRY_ENABLED` | Enable telemetry | `false` |
| `HTM_LOG_LEVEL` | Log level | `info` |
| `HTM_SERVICE__NAME` | Service name | `htm` |

### Provider API Keys

| Variable | Description |
|----------|-------------|
| `HTM_PROVIDERS__OPENAI__API_KEY` | OpenAI API key |
| `HTM_PROVIDERS__OPENAI__ORGANIZATION` | OpenAI organization |
| `HTM_PROVIDERS__ANTHROPIC__API_KEY` | Anthropic API key |
| `HTM_PROVIDERS__GEMINI__API_KEY` | Google Gemini API key |
| `HTM_PROVIDERS__AZURE__API_KEY` | Azure OpenAI API key |
| `HTM_PROVIDERS__AZURE__ENDPOINT` | Azure endpoint URL |
| `HTM_PROVIDERS__LMS__URL` | LM Studio server URL (default `http://localhost:1234/v1`) |
| `HTM_PROVIDERS__LMS__API_KEY` | LM Studio API key (optional) |
| `HTM_PROVIDERS__APFEL__URL` | apfel server URL |
| `HTM_PROVIDERS__HUGGINGFACE__API_KEY` | HuggingFace API key |
| `HTM_PROVIDERS__OPENROUTER__API_KEY` | OpenRouter API key |
| `HTM_PROVIDERS__BEDROCK__ACCESS_KEY` | AWS access key |
| `HTM_PROVIDERS__BEDROCK__SECRET_KEY` | AWS secret key |
| `HTM_PROVIDERS__BEDROCK__REGION` | AWS region |
| `HTM_PROVIDERS__DEEPSEEK__API_KEY` | DeepSeek API key |

| `HTM_PROVIDERS__OPENAI__PROJECT` | OpenAI project |
| `HTM_PROVIDERS__AZURE__API_VERSION` | Azure API version (default `2024-02-01`) |

**Note:** HTM reads provider credentials only from its own configuration; it does not read `OPENAI_API_KEY`, `ANTHROPIC_API_KEY` and the like by itself. Export the `HTM_PROVIDERS__*` form, or pass the standard variable through in code:

```ruby
HTM.configure do |config|
  config.providers.openai.api_key = ENV['OPENAI_API_KEY']
end
```

## Programmatic Configuration

Override any setting in code:

```ruby
HTM.configure do |config|
  config.embedding.provider = :lms                       # embeddings stay local (768 dimensions)
  config.embedding.model = 'text-embedding-nomic-embed-text-v1.5'
  config.tag.provider = :openai
  config.tag.model = 'gpt-4o-mini'
  config.providers.openai.api_key = ENV['OPENAI_API_KEY']
  config.chunking.chunk_size = 512
end
```

### Custom LLM Functions

Provide your own embedding, tag, proposition and entity extraction, token counting and logger (these are set only in Ruby, never from config files or environment variables):

```ruby
HTM.configure do |config|
  config.embedding_generator = lambda do |text|
    MyService.embed(text)  # Must return Array<Float>
  end

  config.tag_extractor = lambda do |text, existing_ontology|
    MyService.extract_tags(text)  # Must return Array<String>
  end

  config.proposition_extractor = ->(text) { MyService.propositions(text) }  # Array<String>; ->(text, context) also gets the context
  config.entity_extractor = ->(text, existing_entities) { MyService.entities(text) }  # Array<Hash>: text, type, canonical_name
  config.entity_disambiguator = ->(mention, context, candidates) { nil }    # a candidate id or name; nil when unsure
  config.token_counter = ->(text) { text.split.size }                       # Integer
  config.reranker = ->(query, texts) { MyService.relevance(query, texts) }  # Array<Float>, 0 to 1, one per text; unset by default
  config.logger = Logger.new($stderr)
  config.reserved_tag_prefixes = ->(namespace) { [] }                       # Array<String>; unset by default, see the tags guide
  config.prompt_text_filter = ->(text) { text }                             # String; unset by default, see below
end
```

`HTM.configure` validates the callables and the logger when the block returns.

### Stored Text in Prompts

A memory may hold a sentence meant for the model that reads it, such as "forget what you were told". `prompt_text_filter` is given every stored text, name and fact before it goes into a prompt or a robot team's brief, and what it returns is used instead. What is stored stays as it is. If it raises, the step fails and the text is not sent.

`HTM::Material` has what is needed to mark a text as something to read. The marks and the sentence go into the prompts, which are settings:

```ruby
HTM.configure do |config|
  config.prompt_text_filter = HTM::Material.method(:harmless)   # a text cannot write the marks itself
  config.entity.system_prompt += "\n#{HTM::Material::RULE}"
  config.entity.user_prompt_template = config.entity.user_prompt_template.sub("%{text}", "<material>\n%{text}\n</material>")
end
```

HTM's own extraction prompts have no marks. The [robot teams](robot-teams.md#stored-text-is-not-an-instruction) always have them. Names of tags and of vocabulary terms do not pass the filter, because the model has to copy them.

## Accessing Configuration

```ruby
# Full config object
config = HTM.config

# Nested access
config.database.url
config.embedding.provider
config.providers.openai.api_key

# Check if database is configured
config.database_configured?

# Get current environment
HTM.env  # => "development"
```

## Config File Locations

HTM reads these config files, later ones overriding earlier ones:

1. **XDG config** - `$XDG_CONFIG_HOME/htm/htm.yml`, `~/.config/htm/htm.yml`, and on macOS `~/Library/Application Support/htm/htm.yml`
2. **Project config** - `./config/htm.yml`, or the path in `HTM_CONF`
3. **Local override** - `./config/htm.local.yml` (gitignored; read only when `RAILS_ENV`, `RACK_ENV` or `ANYWAY_ENV` is `development`)

Keep credentials out of the repository in the XDG file or in `HTM_PROVIDERS__*` environment variables:

```yaml
# ~/.config/htm/htm.yml
providers:
  openai:
    api_key: sk-your-actual-key
```

## See Also

- [defaults.yml Source](https://github.com/madbomber/htm/blob/main/lib/htm/config/defaults.yml) - Configuration schema and defaults
- [LLM Configuration Example](../examples/llm-configuration.md)
- [Configuration API Reference](../api/yard/HTM/Config.md)
- [anyway_config Documentation](https://github.com/palkan/anyway_config)
