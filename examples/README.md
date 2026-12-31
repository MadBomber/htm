# HTM Examples

This directory contains example applications demonstrating various ways to use the HTM (Hierarchical Temporal Memory) gem.

## Quick Start

All examples use the `htm_examples` database, isolated from development and production data.

```bash
# One-time setup: create and configure examples database
asgard examples setup

# Run the basic example
asgard examples basic

# Run all standalone examples
asgard examples all

# Check examples database status
asgard examples status
```

## Prerequisites

1. **PostgreSQL Database** with pgvector extension:
   ```bash
   # Create the examples database (done automatically by asgard examples setup)
   createdb htm_examples
   psql htm_examples -c "CREATE EXTENSION IF NOT EXISTS vector; CREATE EXTENSION IF NOT EXISTS pg_trgm;"
   ```

   > **Note**: All examples use `HTM_ENV=examples` which connects to `htm_examples` database.
   > This isolation prevents examples from polluting development or production data.

2. **LM Studio** (default local LLM provider, `:lms`):
   ```bash
   # Install LM Studio from https://lmstudio.ai (it ships the `lms` CLI)
   ruby examples/00_lms_setup.rb         # start the server, download and load HTM's models
   ```

   The script reads the models from HTM's configuration (embedding, tag,
   proposition, robots), downloads any that are missing (it asks first;
   `--yes` skips the question) and loads them all with `lms load`.

   Loading them up front matters. Any job backend but `:inline` runs the
   embedding, tag and proposition jobs at the same time, and LM Studio's
   "Only Keep Last JIT Loaded Model" setting (Developer > Server Settings,
   on by default) keeps one on-demand model at a time, so the jobs unload
   each other's model and fail with "Model is unloaded". Models loaded with
   `lms load` are never evicted. If you rely on on-demand loading instead,
   turn that setting off.

3. **Model setup** (optional): `00_common.rb` decides which models the
   examples use. Choose one with `--models NAME` on any example, with
   `EXAMPLES_MODELS=NAME`, or by editing `ExampleModels::DEFAULT`:

   | Setup | Embeddings | Tags, propositions, entities | Robot teams |
   |---|---|---|---|
   | `config` (default) | HTM's configuration | HTM's configuration | HTM's configuration |
   | `lms` | LM Studio, nomic | LM Studio, `google/gemma-3-4b` | LM Studio, `openai/gpt-oss-20b` |
   | `qwen` | LM Studio, nomic | LM Studio, `qwen4-35b-a3b-mlx` | LM Studio, `openai/gpt-oss-20b` |
   | `claude_code` | LM Studio, nomic | Claude Code CLI, `claude-haiku-5-5` | LM Studio, `openai/gpt-oss-20b` |

   The Claude Code provider cannot make embeddings or take RubyLLM tools,
   so those roles stay in LM Studio. For the `claude_code` setup run both
   setup scripts:
   ```bash
   ruby examples/00_cc_setup.rb  --models claude_code   # CLI installed and logged in; each model answers
   ruby examples/00_lms_setup.rb --models claude_code   # the embedding and robot models
   ruby examples/01_basic_usage.rb --models claude_code
   ```

4. **Ruby Dependencies**:
   ```bash
   bundle install
   ```

## Available Asgard Tasks

```bash
asgard examples setup    # Set up examples database (create + setup schema)
asgard examples reset    # Reset examples database (drop + create + setup)
asgard examples basic    # Run basic_usage example
asgard examples all      # Run all standalone examples
asgard examples status   # Show examples database status
asgard examples timeframe_demo  # Run the timeframe demo
asgard examples entities_demo   # Run the entities demo
asgard examples narrowing_demo  # Run the narrowing demo
asgard examples pubmed --limit 3  # Remember 3 articles of a PubMed RSS feed, in htm_pubmed
asgard examples          # Same as asgard examples basic
```

---

## Example Progression

Examples are numbered to indicate recommended learning order, from basic concepts to advanced features.

### 00_create_examples_db.rb

**Database setup for examples.**

Creates and configures the `htm_examples` database. Run this first before other examples.

```bash
ruby examples/00_create_examples_db.rb
```

### 00_lms_setup.rb

**LM Studio setup for examples.**

Starts the LM Studio server, downloads the models HTM is configured to use and loads them all, so concurrent background jobs never unload each other's model. Run it again any time; it only does what is missing.

```bash
ruby examples/00_lms_setup.rb          # asks before downloading
ruby examples/00_lms_setup.rb --yes    # downloads without asking
```

---

### 00_cc_setup.rb

**Claude Code setup for examples.**

Checks that the `claude` CLI is installed and logged in, lists the HTM roles that use the `claude_code` provider in the chosen model setup, and asks each of their models for a one-word reply (it asks first; `--yes` skips the question). Embeddings still come from LM Studio, so run `00_lms_setup.rb` with the same `--models` as well.

```bash
ruby examples/00_cc_setup.rb --models claude_code          # asks before the test replies
ruby examples/00_cc_setup.rb --models claude_code --yes    # tests without asking
```

### 00_common.rb

**Model setups shared by every example.** `examples_helper.rb` loads it and applies the setup chosen with `--models NAME`, `EXAMPLES_MODELS=NAME` or `ExampleModels::DEFAULT` (`config`, `lms`, `qwen` or `claude_code`; see Prerequisites).

---

### 01_basic_usage.rb

**Getting started with HTM fundamentals.**

Demonstrates the core API: configuring HTM, registering a robot, and using the three primary methods (`remember`, `recall`, `forget`).

```bash
ruby examples/01_basic_usage.rb
```

**Features:**
- HTM configuration (providers and models from the config files)
- Robot initialization
- Storing memories with `remember()`
- Retrieving memories with `recall()` (fulltext search)
- Understanding async embedding/tag generation

---

### 02_config_file_example/

**Configuration management with source tracing.**

Demonstrates how HTM uses `myway_config` (built on `anyway_config`) for layered configuration from multiple sources, with source tracing to show where each value originated.

```bash
cd examples/02_config_file_example
ruby show_config.rb
```

**Features:**
- Configuration priority order (defaults → XDG → project or `HTM_CONF` file → env vars)
- Source tracing showing origin of each config value
- `HTM_CONF` environment variable for custom config file paths
- Environment-specific configuration (`HTM_ENV`)
- Generating config templates with `htm config`

**Usage examples:**
```bash
# Basic
ruby show_config.rb

# Also load ./config/htm.local.yml
RACK_ENV=development ruby show_config.rb

# Use custom config file
HTM_CONF=./custom_config.yml ruby show_config.rb

# Override with environment variables
HTM_EMBEDDING__MODEL=text-embedding-mxbai-embed-large-v1 ruby show_config.rb

# Different environment
HTM_ENV=production ruby show_config.rb
```

See [02_config_file_example/README.md](02_config_file_example/README.md) for detailed documentation.

---

### 03_custom_llm_configuration.rb

**Flexible LLM integration patterns.**

Shows how to configure HTM with custom embedding and tag generation methods, supporting multiple LLM providers or custom infrastructure.

```bash
ruby examples/03_custom_llm_configuration.rb
```

**Features:**
- Default configuration (RubyLLM + LM Studio)
- Custom lambdas for embedding generation
- Custom lambdas for tag extraction
- Service object integration pattern
- Mixed configuration (custom embedding + default tags)
- Provider settings for the default generators (LM Studio)

---

### 04_file_loader_usage.rb

**Loading documents into long-term memory.**

Demonstrates loading markdown files with automatic paragraph chunking, YAML frontmatter extraction, and source tracking for re-sync.

```bash
ruby examples/04_file_loader_usage.rb
```

**Features:**
- Single file loading with `load_file()`
- Directory loading with glob patterns via `load_directory()`
- YAML frontmatter extraction (title, author, tags)
- Querying nodes from a specific file
- Re-sync behavior (skip unchanged files)
- Force reload option
- Unloading files with `unload_file()`

---

### 05_timeframe_demo.rb

**Flexible time-based filtering for recall.**

Part 1 shows every timeframe input `recall()` accepts and what it normalizes to. Part 2 stores memories with event times and recalls them, showing that a timeframe filters on when a memory happened (`occurred_at`), not when HTM stored it.

```bash
ruby examples/05_timeframe_demo.rb
```

**Features:**
- No filter (`nil`)
- Date/DateTime/Time objects (entire day)
- Range for precise time windows
- Natural language strings ("yesterday", "last week", "few days ago")
- Weekend expressions ("last weekend", "2 weekends ago")
- Automatic extraction (`:auto`) from query text
- Multiple time windows (array of ranges)
- Event time: `remember(..., occurred_at:, occurred_until:)` (`stated`), times read from the text (`inferred`), or neither (`recorded`)
- Span overlap: an event spanning several days is found by a search for any day in it
- `time_axis: :recorded` to filter on when HTM stored the memory
- `as_of:` with `valid_from`/`valid_until` to recall what was true at a moment

Its memories carry `metadata: { demo: "05_timeframe_demo" }`; each run deletes the previous run's. Enrichment runs inline, so LM Studio must be serving.

---

### 06_example_app/

**Full-featured HTM demonstration with RubyLLM integration.**

A standalone application showing complete HTM workflow with database connection, LM Studio integration, memory operations, and multiple search strategies.

```bash
ruby examples/06_example_app/app.rb
```

**Features:**
- Database connection verification
- RubyLLM configuration for embeddings and tags
- Async embedding/tag generation with wait
- Comparison of search strategies (:fulltext, :vector, :hybrid)
- Detailed output of generated tags and embeddings

---

### 07_cli_app/

**Interactive command-line application.**

A REPL-style CLI demonstrating synchronous job execution with the `:inline` backend, ideal for CLI tools and scripts.

```bash
ruby examples/07_cli_app/htm_cli.rb
```

**Commands:**
- `remember <text>` - Store information (waits for embedding/tags); shows when it happened and the time source
- `recall <topic>` - Hybrid search with LLM-powered response generation; a time in the topic ("billing last week") filters on when memories happened
- `tags [prefix]` - List all tags with linked node content
- `stats` - Memory statistics
- `help` - Show help
- `exit` - Quit

**Features:**
- Synchronous job execution (`:inline` backend)
- Real-time progress feedback
- Tag extraction visibility during search
- Hybrid search
- RubyLLM chat integration for context-aware responses
- Response storage in long-term memory

See [07_cli_app/README.md](07_cli_app/README.md) for detailed documentation.

---

### 09_mcp_client.rb

**Model Context Protocol (MCP) client for AI assistants.**

An interactive chat client that connects to an MCP server via STDIO using RubyLLM's built-in MCP client (`RubyLLM::MCP`) and uses a local LM Studio model for conversation. This enables AI assistants like Claude Desktop to use HTM's memory capabilities.

```bash
ruby examples/09_mcp_client.rb
```

The MCP server it starts (`htm mcp`) is part of the [htm-cli](https://github.com/MadBomber/htm-cli) gem, a development dependency of this repository; the example stops with a hint when the gem is not installed.

**Features:**
- Prompts for robot name on startup (or uses `HTM_ROBOT_NAME` env var)
- Calls the server's `SetRobotTool` (exposed as `set_robot`) to establish robot identity
- Offers to restore previous session from working memory
- Connects to MCP server automatically via STDIO transport
- Interactive chat loop with tool calling
- LLM decides when to remember/recall information
- Logs tool calls and results for visibility

**Commands:**
- `/tools` - List available MCP tools
- `/resources` - List available MCP resources
- `/stats` - Show memory statistics
- `/tags` - List all tags
- `/clear` - Clear chat history
- `/help` - Show help
- `/exit` - Quit

**Example startup and conversation:**
```
$ ruby examples/09_mcp_client.rb
Connecting to HTM MCP server...
[✓] Connected to HTM MCP server
[✓] Found 74 tools:
    - set_robot: Set the robot identity for this session...
    - get_robot: Get information about the current robot...
    - get_working_memory: Get all working memory contents...
    ...

Enter your robot name (or press Enter for "Assistant"): alice-assistant
[✓] Robot name: alice-assistant
Setting robot identity on MCP server...
[✓] Robot identity set: alice-assistant (id=5, nodes=12)

Found 3 memories in working memory from previous session.
Restore previous session? (y/N): y
[✓] Will restore 3 memories after chat setup

Initializing chat with openai/gpt-oss-20b...
[✓] Chat initialized with tools attached
Restoring 3 memories to chat context...
[✓] Restored 3 memories to chat context

======================================================================
HTM MCP Client - AI Chat with Memory Tools
======================================================================

Robot: alice-assistant
Model: openai/gpt-oss-20b (via LM Studio)
...

you> What's the API rate limit?

assistant> The API rate limit is 1000 requests per minute.
```

**Additional dependencies:**
```bash
lms server start
lms get openai/gpt-oss-20b  # Or another model that supports tool calling
```

**Environment Variables:**
- `HTM_DATABASE__URL` - Not needed: `examples_helper.rb` sets it to `htm_examples` and refuses a URL that does not name an examples database
- `HTM_PROVIDERS__LMS__URL` - LM Studio server URL (default: http://localhost:1234/v1)
- `CHAT_MODEL` - LM Studio model id to chat with (default: openai/gpt-oss-20b)
- `HTM_ROBOT_NAME` - Robot name (optional, prompts if not set)

---

### 10_telemetry/

**Live Grafana dashboard for HTM metrics.**

A complete telemetry demo using Homebrew-installed Prometheus and Grafana to visualize HTM metrics in real-time graphs.

```bash
cd examples/10_telemetry
bundle install          # its own Gemfile: htm, prometheus-client, webrick
bundle exec ruby demo.rb
```

The demo automatically:
- Checks that Prometheus and Grafana are installed via Homebrew
- Starts both services if not running
- Configures Prometheus to scrape the demo's metrics
- Cleans up previous demo data
- Opens Grafana in your browser

**Features:**
- Live updating dashboard with job counts, latencies, cache hit rates
- Pre-built Grafana dashboard JSON
- No Docker required - uses native macOS services

**Dependencies:**
```bash
brew install prometheus grafana
```

See [10_telemetry/README.md](10_telemetry/README.md) for detailed setup instructions.

---

### 11_robot_groups/

**Multi-robot coordination with shared working memory.**

Demonstrates high-availability patterns with shared working memory, failover, and real-time synchronization via PostgreSQL LISTEN/NOTIFY.

#### same_process.rb

Single-process demonstration of robot groups:

```bash
ruby examples/11_robot_groups/same_process.rb
```

**Scenarios demonstrated:**
1. Creating a group with primary + standby robots
2. Adding shared memories
3. Verifying synchronization
4. Simulating failover (primary dies, standby takes over)
5. Verifying standby has full context
6. Dynamic scaling (adding new robots)
7. Collaborative memory (multiple robots adding)
8. Real-time sync via PostgreSQL LISTEN/NOTIFY

#### multi_process.rb

Cross-process demonstration with separate Ruby processes:

```bash
ruby examples/11_robot_groups/multi_process.rb
```

**Scenarios demonstrated:**
1. Spawning robot worker processes
2. Cross-process memory sharing
3. Collaborative memory updates
4. Failover when a process dies
5. Dynamic scaling (adding new processes)

**Key concepts:**
- **Shared Working Memory**: Multiple robots share context via `robot_nodes` table
- **Active/Passive Roles**: Active robots participate; passive robots maintain warm standby
- **Failover**: Instant takeover with full context already loaded
- **Real-time Sync**: PostgreSQL LISTEN/NOTIFY for in-memory cache coordination

---

### 13_entities_demo.rb

**Named entities: who and what memory is about.**

Turns on entity extraction, remembers a few memories that write the same people and organizations in different ways ("Alice Chen", "Dr. Chen", "A. Chen"), and then works with the entities HTM found.

```bash
ruby examples/13_entities_demo.rb
```

**Features:**
- Enabling extraction (`config.entity.enabled = true`; off by default)
- Each memory's mentions: the text as written and the entity it resolved to
- Linking entities yourself with `remember(entities:)`, which works with extraction off
- Listing entities with their aliases and mention counts (`htm.entities`)
- Entity-scoped recall: `entity:`, `entities:` with `entity_match: :all`, `entity_type:`, and hybrid search's `entity_matches`
- `related_entities`: who is mentioned together
- `merge_entities` (reversible) to make "A. Chen" and "Alice Chen" one person
- `timeline(entity:)` and `first_mention`

Its memories carry `metadata: { demo: "13_entities_demo" }`; each run deletes the previous run's, and the entities left with no mention. Enrichment runs inline, so LM Studio must be serving; if the entity model cannot be reached, the demo says so and stops. What the model finds can differ a little from run to run.

The same features from the command line (`htm entities`, `htm recall --entity`, `htm timeline --entity`, merges, the entity curator) are a set of shell scripts in the [htm-cli](https://github.com/MadBomber/htm-cli) repository's `examples/` directory. They were `examples/ner_cli_script_examples` here until the `htm` command moved to that gem.

### 14_pubmed_rss/

**An RSS feed as memory: what a PubMed search finds.**

Reads the RSS feed of a saved PubMed search ("down syndrome"), remembers each article's title and abstract, and asks memory about them.

```bash
asgard examples pubmed --limit 3     # store 3 new articles
asgard examples pubmed               # up to 200, all the feed has
asgard examples pubmed --query-only  # only the questions
```

**Features:**
- A database of its own, `htm_pubmed`, created on the first run; `--reset` empties it
- PMID, DOI, PMC id, journal, authors and link in each article's metadata; the publication date as its event time
- Articles already stored are skipped, so a later run adds what is new. Ctrl-C deletes the half-finished article, and the next run goes on from there
- The bundled `biomedical` domain profile: genes, diseases, chemicals and more as entities
- The MeSH headings of each article's PubMed record as tags, asked for by PMID; an article PubMed has not indexed yet is asked about again in the next run. This needs MeSH in the database: with `HTM_ENV=pubmed` and `HTM_DATABASE__URL` set to `htm_pubmed`, run `htm domains import mesh desc2026.gz --as vocabulary --name mesh` ([download](https://nlmpubs.nlm.nih.gov/projects/mesh/MESH_FILES/xmlmesh/desc2026.gz)), again after `--reset`. Without it the step is skipped
- Hybrid recall limited to the articles, the most mentioned entities, and what is mentioned with Down syndrome

It uses the `qwen` model setup unless `--models` or `EXAMPLES_MODELS` names another; load its models with `ruby examples/00_lms_setup.rb --models qwen`. An article takes about a minute on an M2 Max, so the whole feed (174 articles in December 2026) takes about three hours. `asgard examples all` leaves this example out.

### 15_pubmed_graph/

**A memory database as a picture.**

Draws everything in `htm_pubmed`, the database that `14_pubmed_rss` fills, as a force-directed graph. Run that one first.

```bash
asgard examples pubmed_graph
open examples/15_pubmed_graph/pubmed_graph.html
```

**Features:**
- Points: articles, their propositions, entities, tags and the robot. Lines: derived from, mentions, tagged, same entities, similar text and remembered by
- Topics: articles that name the same entities, have the same tags or similar text are grouped, outlined and named, without a model. Click a topic to see only its points and read what is in it; turn off "Group by topic" for the plain layout
- Search, switch each kind of point or line on and off, and set the line thickness and the least similarity to draw. Click a point to read it and go through its connections; drag to move it
- One HTML file with the data in it: no server, no network and no model. It needs a browser with WebGL 2. It is a snapshot, so run it again after storing more articles; git ignores it

**The Atlas**, in the same directory, is a web application over the same database: the graph, a knowledge graph, charts, search, robots that answer questions with citations, and the state of the memory. It has its own `Gemfile` and [README](15_pubmed_graph/README.md).

```bash
(cd examples/15_pubmed_graph && bundle install)   # once
asgard examples pubmed_atlas                      # http://127.0.0.1:4715
```

---

### 16_narrowing_demo.rb

**Narrowing a search: counts, facets, pages and documents.**

Stores three short documents as several memories each, with tags and metadata, then does what a search page does, step by step.

```bash
ruby examples/16_narrowing_demo.rb
```

**Features:**
- `htm.count`: how many memories a search matches, with or without a topic
- `htm.facets`: how the matches spread over tags, metadata values and years
- `except:`, which counts a facet as if its own filter were off, so the choices not taken keep their counts
- A list as a metadata value, which means one of its values
- Pages with `limit:` and `offset:`, and `observe: false`, which leaves working memory, access counts and the recall log alone
- `distinct: "document_id"`: counting and listing documents stored as several memories
- `recall(nil, tags:, tag_match: :all)`: what the filters keep, newest first

Everything uses the full-text strategy, so the counts are exact and no model reads a query. The demo gives its memories their tags and turns tag extraction off for itself, so the counts are the same on every run; LM Studio is only asked for embeddings, which the demo does not need. Its memories live in the `narrowing-demo` namespace, and each run deletes the previous run's.

The same from the command line (`htm count`, `htm facets`, `htm recall --tag --offset --distinct --no-observe`) is `examples/19_narrowing.sh` in the [htm-cli](https://github.com/MadBomber/htm-cli) repository.

## Directory Structure

```
examples/
├── README.md                           # This file
├── examples_helper.rb                  # Shared setup for all examples
├── 00_common.rb                        # Model setups (--models)
├── 00_create_examples_db.rb            # Database setup
├── 00_lms_setup.rb                     # LM Studio server and models
├── 00_cc_setup.rb                      # Claude Code CLI check
├── 01_basic_usage.rb                   # Core API demonstration
├── 02_config_file_example/
│   ├── show_config.rb                  # Config source tracing demo
│   ├── custom_config.yml               # Example for HTM_CONF
│   ├── README.md                       # Configuration documentation
│   └── config/
│       └── htm.local.yml               # Local overrides (RACK_ENV=development)
├── 03_custom_llm_configuration.rb      # LLM integration patterns
├── 04_file_loader_usage.rb             # Document loading
├── 05_timeframe_demo.rb                # Time-based recall, event time, as_of
├── 06_example_app/
│   ├── app.rb                          # Full-featured demo app
│   └── .loki                           # asgard tasks (start, bootstrap)
├── 07_cli_app/
│   ├── htm_cli.rb                      # Interactive CLI
│   └── README.md                       # Detailed CLI documentation
├── 09_mcp_client.rb                    # MCP client with chat interface
├── 10_telemetry/
│   ├── demo.rb                         # Live Grafana metrics dashboard
│   ├── Gemfile                         # The demo's own gems
│   ├── README.md
│   ├── SETUP_README.md
│   └── grafana/dashboards/htm-metrics.json
├── 11_robot_groups/
│   ├── README.md
│   ├── same_process.rb                 # Single-process robot groups
│   ├── multi_process.rb                # Multi-process coordination
│   └── lib/
│       └── robot_worker.rb             # Worker process for multi_process.rb
├── 13_entities_demo.rb                 # Named entities: extraction, recall, merge, timeline
├── 14_pubmed_rss/
│   ├── pubmed_rss.rb                   # Remembers a PubMed search's RSS feed, in htm_pubmed
│   ├── pubmed_feed.rb                  # Reads the feed
│   └── pubmed_mesh.rb                  # Tags the articles with their MeSH headings
├── 15_pubmed_graph/
│   ├── pubmed_graph.rb                 # Draws htm_pubmed as a graph, in pubmed_graph.html
│   ├── pubmed_clusters.rb              # Groups the articles by topic
│   ├── pubmed_graph_template.html      # The page it fills in
│   └── app.rb                          # The Atlas: the same database as a web application
└── 16_narrowing_demo.rb                # Narrowing a search: count, facets, pages, documents
```

---

## Choosing the Right Example

| Use Case | Example |
|----------|---------|
| Database setup | `00_create_examples_db.rb` |
| LM Studio models | `00_lms_setup.rb` |
| Learning HTM basics | `01_basic_usage.rb` |
| Configuration management | `02_config_file_example/` |
| Custom LLM integration | `03_custom_llm_configuration.rb` |
| Loading documents/files | `04_file_loader_usage.rb` |
| Time-based queries | `05_timeframe_demo.rb` |
| Full-featured demo | `06_example_app/` |
| CLI tool | `07_cli_app/` |
| MCP client with chat | `09_mcp_client.rb` |
| Production observability | `10_telemetry/` |
| Multi-robot coordination | `11_robot_groups/` |
| People, organizations and other named entities | `13_entities_demo.rb` |
| Counting, facets and paging for a search page | `16_narrowing_demo.rb` |
| Ingesting an RSS feed | `14_pubmed_rss/` |
| Seeing a database as a graph | `15_pubmed_graph/` |
| A web application over a memory, with robots | `15_pubmed_graph/app.rb` |
| Named entities from the `htm` command line | `examples/` in the [htm-cli](https://github.com/MadBomber/htm-cli) repository |
