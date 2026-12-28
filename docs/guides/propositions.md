# Propositions: Atomic Fact Extraction

Proposition extraction breaks complex text into atomic, self-contained factual statements. This improves RAG retrieval accuracy by storing granular facts that can be matched more precisely.

## Overview

Proposition extraction is enabled by default (`proposition.enabled: true`). When it is on, HTM:

1. Stores the original content as a node
2. Enqueues a `GeneratePropositionsJob` that extracts atomic propositions from the content
3. Creates an independent node for each proposition
4. Gives each proposition its own embedding and tags

## What is a Proposition?

A proposition is an atomic factual statement that:

- Expresses a **single fact** or claim
- Is **understandable without context**
- Uses **full names**, not pronouns
- Includes relevant **dates, times, and qualifiers**
- States dates **absolutely** ("on December 14, 2026", not "yesterday"), one date per proposition
- Contains **one subject-predicate relationship**
- Keeps a **change** whole ("The team switched from Redis to Valkey in March 2026"), not only the new state
- **Names the speaker** when the source is a conversation ("The assistant suggested...")
- Says **what a document says**, not that a document was shared

### Example

**Original text:**
> "In 1969, Neil Armstrong became the first person to walk on the Moon during Apollo 11."

**Extracted propositions:**
- "Neil Armstrong was an astronaut."
- "Neil Armstrong walked on the Moon in 1969."
- "Neil Armstrong was the first person to walk on the Moon."
- "Neil Armstrong walked on the Moon during the Apollo 11 mission."
- "The Apollo 11 mission occurred in 1969."

## Configuration

### Enable or Disable Proposition Extraction

Extraction is on unless you turn it off:

```ruby
# Via configuration block
HTM.configure do |config|
  config.proposition.enabled = true   # false turns extraction off
  config.proposition.provider = :lms  # or :openai, :anthropic, :claude_code, etc.
  config.proposition.model = 'google/gemma-3-4b'
end

# Or via environment variable
# HTM_PROPOSITION__ENABLED=false
```

`proposition.min_length` (10 characters), `proposition.max_length` (1000 characters) and `proposition.min_words` (5 words) bound what counts as a proposition; lines from the LLM outside these limits are dropped. See [What Is Kept from the Reply](#what-is-kept-from-the-reply) for the other lines that are.

`proposition.context_limit` (1000 characters) and `proposition.existing_limit` (0, off) set how much the extractor is shown around the content: see [Context for the Extractor](#context-for-the-extractor).

### Provider Options

Proposition extraction uses LLM chat completion. Configure your preferred provider:

| Provider | Model Examples |
|----------|----------------|
| `:lms` (LM Studio, default) | `google/gemma-3-4b`, or any chat model downloaded in LM Studio |
| `:openai` | `gpt-4o-mini`, `gpt-4o` |
| `:anthropic` | `claude-3-haiku-20240307` |
| `:gemini` | `gemini-1.5-flash` |
| `:claude_code`, `:codex`, `:copilot` | Chat via the respective CLI (no embeddings) |
| `:apfel` | Apple on-device Foundation Models |

```ruby
HTM.configure do |config|
  config.proposition.enabled = true

  # Use OpenAI for higher quality extraction
  config.proposition.provider = :openai
  config.proposition.model = 'gpt-4o-mini'
end
```

## How It Works

### Workflow

```mermaid
sequenceDiagram
    participant User
    participant HTM
    participant Job as GeneratePropositionsJob
    participant PropositionService
    participant LLM
    participant Database

    User->>HTM: remember("Complex text...")
    HTM->>Database: Save original node
    HTM->>Job: Enqueue (background)
    HTM-->>User: node_id
    Job->>Database: Read context (previous chunk, date, speaker)
    Job->>PropositionService: extract_attributed(content, context)
    PropositionService->>LLM: Parse into atomic facts
    LLM-->>PropositionService: ["Prop 1", "Prop 2", ...]
    loop For each proposition
        Job->>Database: Create proposition node + derived_from link
    end
    Job->>Job: Enqueue embeddings and tags of the new propositions
```

### What Is Kept from the Reply

The prompts ask the model for one dash-prefixed line per proposition, or for the word `NONE` when the text holds no facts. A reply is read like this:

1. **When any line is a list item** (`-`, `*`, `•` or `1.`), only the list items are kept. A preamble ("Here are the propositions:") and closing remarks are dropped.
2. **When no line is a list item**, each line is read as a proposition, for models that ignore the format.
3. **`NONE` is an empty reply**, whatever its case, bulleted or not.
4. **A line that reports there was nothing to extract is dropped**: "Nothing to extract — the text contains only questions", "There are no extractable facts in the text". Only a line that begins that way is, so a fact such as "There are no backups of the staging database" is stored.

Each line dropped for one of these reasons is logged at `debug`. The rules are in `HTM::PropositionReply`. They apply to the default extractor and to a custom one that returns a String; the elements of a returned Array are only checked against rules 3 and 4 and the length limits.

HTM versions before this rule stored such replies as propositions. HTM does not delete them by itself. This lists the ones in your database; pass an id to `htm.forget` to remove it:

```ruby
HTM::Models::Node.propositions.all
                 .select { |node| HTM::PropositionReply.non_answer?(node.content) }
                 .each { |node| puts "#{node.id}: #{node.content}" }
```

`htm db rebuild_propositions` removes them too, by extracting every proposition again with the model.

### Proposition Nodes

Proposition nodes have the [epistemic status](epistemic-status.md) `extracted`: they restate their source rather than adding anything to it. (A file chunk is also `extracted`; a proposition is an extracted node with no `source_id`.) Each one also gets a `derived_from` row in `node_links`, with `process: 'proposition_job'`, that points at the node it was extracted from. Forgetting that node [forgets the proposition too](#forgetting-a-memory). A proposition whose text is already stored is not created twice.

A proposition takes its source's [event time](event-time.md) (`time_source: 'derived'`), unless it states its own ("... in March 2025"), which is read relative to when the source was recorded.

A proposition also inherits its source's [named entities](entities.md#propositions): each entity the source mentions is linked to the proposition when the proposition's text names it (by canonical name, alias or the spelling the source used). No LLM is called for this, and it happens whether or not entity extraction is enabled, so entities linked by hand are inherited too.

## Context for the Extractor

A node's content alone often cannot be turned into facts that stand on their own: "We did that yesterday, it broke the export" names nothing and has no date. So the job gives the extractor four more things, each a placeholder in `proposition.user_prompt_template`:

| Placeholder | What it holds | Where it comes from | Used for |
|-------------|---------------|---------------------|----------|
| `%{preceding_context}` | The text just before the content | The previous chunk of the same file, cut to its last `proposition.context_limit` characters | Resolving references ("it", "that change"). Nothing is extracted from it |
| `%{observed_on}` | The date the content is from, e.g. `2026-12-15 (Tuesday)` | The node's `occurred_at` | Rewriting "yesterday" and "last week" as absolute dates |
| `%{speaker}` | Who said the content | The node's `metadata.speaker`, when the caller set it | Naming the speaker of a conversation turn |
| `%{existing}` | The nearest propositions already stored | A vector search from the node's embedding, `proposition.existing_limit` results | Avoiding duplicates only |

A value that is not known is shown as `(none)` or `(unknown)`. `HTM::PropositionContext.for(node)` builds the four values.

```ruby
HTM.configure do |config|
  config.proposition.context_limit = 2000   # characters of preceding context; 0 gives none
  config.proposition.existing_limit = 5     # nearest stored propositions; 0 (the default) is off
end
```

**Limits of each value:**

- **Preceding context is found for file chunks only.** HTM has no sessions yet, so it cannot tell which earlier memories belong to the same conversation as a remembered turn. If you have the conversation, extract with it yourself (see [Direct Extraction](#direct-extraction)).
- **`%{existing}` is off by default** because it costs one vector query per extraction. It uses the embedding the node already has and never generates one, so a node whose embedding job has not finished yet gets an empty list. That is the usual case with an asynchronous job backend, where the embedding and proposition jobs of a new node run side by side.
- **The date is the node's event time**, not today's date: a file loaded in June with `date: 2026-03-03` in its frontmatter has its "yesterday" read as March 2.

### Speakers

The prompt asks the extractor to begin a proposition taken from a conversation with a marker: `[speaker: assistant] The assistant suggested moving the invoices to the new API.` HTM removes the marker from the text and stores the name, in lowercase, as `metadata.speaker` of the proposition node. A proposition without a marker takes the speaker of its source node, if that node has one. Other propositions have no `speaker` key.

```ruby
htm.remember("You could move the invoices to the new API next week.", metadata: { speaker: "assistant" })
htm.remember("Our billing runs on Stripe.", metadata: { speaker: "user" })

# What the user stated, without what the assistant proposed
htm.recall("billing", metadata: { speaker: "user" })
```

The metadata filter matches the source nodes and their propositions alike, since both carry `speaker`.

### Propositions and Metadata

`speaker` is the only metadata a proposition takes from its source. Another `metadata:` filter, such as `{ journal: "Cell Rep" }`, finds the sources and not their propositions, because one proposition can be extracted from several memories whose metadata differ. A proposition does have tags, entities and an event time of its own, so a filter on those alone can find both.

To search documents, name the key that tells them apart: `distinct: "document_id"` leaves propositions out of `recall`, `count` and `facets` alike, whatever the other filters are. See [Documents Stored in Pieces](recalling-memories.md#documents-stored-in-pieces).

### Custom Prompts and Extractors

A prompt of your own may use any of the placeholders or none of them. A prompt written with only `%{text}` keeps working; the other values are then not shown to the model.

A custom `config.proposition_extractor` is called with the content, and with the context as a second argument when it takes one:

```ruby
config.proposition_extractor = ->(text) { MyService.propositions(text) }

config.proposition_extractor = lambda do |text, context|
  # context: { preceding_context: String, observed_on: Time, speaker: String or nil, existing: Array<String> }
  MyService.propositions(text, before: context[:preceding_context], date: context[:observed_on])
end
```

It returns an Array of Strings (or one String, a proposition per line, read as described in [What Is Kept from the Reply](#what-is-kept-from-the-reply)); a `[speaker: NAME]` marker at the start of a proposition is read as described above.

## Usage

### Basic Usage

```ruby
htm = HTM.new(robot_name: "Proposition Demo")

# With extraction enabled (the default), this creates multiple nodes
node_id = htm.remember(
  "PostgreSQL 16 was released in September 2023 with improved query performance and new JSON features."
)

# The original node is stored at once; the job then adds propositions such as:
# - "PostgreSQL 16 was released in September 2023."
# - "PostgreSQL 16 includes improved query performance."
# - "PostgreSQL 16 includes new JSON features."
```

### Direct Extraction

You can extract propositions without storing them (`HTM.extract_propositions` calls `HTM::PropositionService.extract` directly, whether or not `proposition.enabled` is set):

```ruby
propositions = HTM.extract_propositions(
  "Ruby 3.3 introduced YJIT improvements and the Prism parser."
)
# => [
#   "Ruby 3.3 introduced YJIT improvements.",
#   "Ruby 3.3 introduced the Prism parser.",
#   "YJIT is a just-in-time compiler for Ruby.",
#   "Prism is a parser for Ruby."
# ]

# Manually store if needed
propositions.each { |p| htm.remember(p) }
```

Direct extraction knows nothing about the text but what you pass. Give it the [context](#context-for-the-extractor) as keywords, all optional; this is how to supply the earlier turns of a conversation:

```ruby
HTM.extract_propositions(
  "We did that yesterday, it broke the export.",
  preceding_context: "User: Our billing runs on Stripe.\nAssistant: You could move the invoices to the new API next week.",
  observed_on: Date.new(2026, 12, 15),
  speaker: "user"
)
# => ["The user moved the invoices to the new API on December 14, 2026.",
#     "Moving the invoices to the new API broke the export on December 14, 2026."]
```

`HTM::PropositionService.extract_attributed(text, context: { ... })` returns the same propositions as `Proposition` values with `text` and `speaker`.

### Querying Propositions

```ruby
# Find all proposition nodes
propositions = HTM::Models::Node.propositions

# Find propositions from a specific source (derived_from links)
related = HTM::Models::Node.from_sources([123])

# Include propositions in recall (default behavior)
results = htm.recall("PostgreSQL features", strategy: :hybrid)
```

## Forgetting a Memory

A proposition states a fact of its source, so `forget` removes both:

```ruby
node_id = htm.remember("My door code is 4471")
# The job adds "The user's door code is 4471."

htm.forget(node_id)    # soft-deletes the memory and the proposition
htm.restore(node_id)   # brings both back
htm.forget(node_id, soft: false, confirm: :confirmed)   # deletes both for good
```

`forget_content`, `forget_entity`, `unload_file` and a chunk that leaves its file work the same way. A proposition stays when:

- **another active memory yields it too.** It then goes with the last of them. After that, restoring an earlier source does not bring it back; restoring the last one does;
- **it was also remembered directly**, with `htm.remember` and the same text. HTM compares the proposition's `restated_count` with its `derived_from` links. When the two do not settle it, the proposition is kept: databases from before HTM 0.3.0 can hold a shared proposition with a higher count than it has links.

A propositions job that is still running when its memory is forgotten stores nothing more.

`forget` does **not** cover:

- **digests and consolidated memories.** What the archivist or the consolidator wrote from several memories is a memory of its own. It may restate the fact, so look for it and forget it by its own id;
- **the originals behind a digest.** Forgetting a digest leaves the propositions of the memories it archived. Likewise, forgetting a memory leaves the propositions of those it superseded;
- **other memories that say the same in other words**, a source's or another one's;
- **the in-memory working memory of other running robots.** The database no longer lists the memory for any robot, but another process or group member drops what it already holds only when it evicts, clears or reloads it.

To see what is still recalled, search for it after forgetting:

```ruby
htm.recall("door code", strategy: :hybrid, raw: true).each { |row| puts "#{row['id']}: #{row['content']}" }
```

## Recursion Prevention

Proposition nodes do **not** trigger further proposition extraction. This prevents infinite recursion: the job stores propositions directly, without `remember`, and skips any node it made itself (one with a `derived_from` link whose `process` is `proposition_job`). Every node `remember` newly stores gets the job, file chunks included, so a loaded file yields propositions; a `remember` that matched an existing node does not:

```ruby
# Original node → triggers proposition extraction
htm.remember("Complex statement about many things.")

# Proposition nodes → do NOT trigger extraction
# (they are stored by the job, never through remember)
```

## Embeddings and Tags of Propositions

Every proposition is a node and needs an embedding and tags. A memory with three propositions would cost four embedding requests and four tag calls, so HTM can share calls between the propositions of one memory.

**Embeddings** are requested together (`proposition.batch_embeddings`, on by default): one request for all the propositions of a memory, up to 64 at a time. With the default LM Studio model the vectors matched those of texts sent alone (cosine similarity 1.0).

**Tags** depend on `proposition.tag_mode`:

| Mode | Tag calls for a memory with n propositions | What the propositions get |
|------|------|------|
| `:each` (default) | 1 + n | Tags chosen for each proposition alone |
| `:batch` | 2 (one more for every further 20 propositions) | Tags chosen for each proposition, in one call that shows them all |
| `:inherit` | 1 | All the tags of the memory they came from |

```ruby
HTM.configure do |config|
  config.proposition.tag_mode = :batch
end
```

With `tag.mode` `controlled` or `mixed` every text has [vocabulary terms](tags.md#tagging-from-a-published-vocabulary) of its own to choose from, so `:batch` works as `:each`.

`:each` is the default because the effect of the other two on recall has not been measured. `:inherit` gives every proposition of a memory the same tags, so a tag cannot tell those propositions apart; it suits short memories about one subject. To compare the modes on your models, run the [benchmark](../development/benchmark.md) with `--propositions on --proposition-tags MODE`.

**When a shared call goes wrong.** In `:batch` mode the propositions are numbered and the model must answer with one numbered line for each. If a number is missing, repeated or extra, or an answer is empty, the whole reply is dropped and each proposition is tagged with a call of its own. No tag is ever matched to a proposition by guesswork. An embedding request that fails or returns the wrong number of vectors is handled the same way. A shared request counts as one call for the circuit breaker, and nothing more is tried while the breaker is open. With the `:sidekiq` and `:active_job` backends the job is then [run again later](adding-memories.md#when-a-job-fails), for the propositions that are not done yet.

**Custom callables.** A `tag_extractor` or `embedding_generator` of your own handles one text and keeps working in every mode, with one call per proposition. To share calls, give it a `batch` method too:

```ruby
class MyEmbedder
  def call(text) = client.embed([text]).first
  def batch(texts) = client.embed(texts)   # one vector per text, in order
end

class MyTagger
  def call(text, existing_tags) = tag([text], existing_tags).first
  def batch(texts, existing_tags) = tag(texts, existing_tags)   # one Array of tags per text, in order
end
```

**Inherited tags** are linked when the memory is tagged and when its propositions are stored, whichever comes last. Tags added to the memory by hand later are not copied. A soft-deleted tag link of a proposition is not put back.

## Performance Considerations

### Processing Time

Proposition extraction adds latency:

| Provider | Typical Latency |
|----------|-----------------|
| LM Studio (local) | 1-3 seconds |
| OpenAI | 0.5-1 second |
| Anthropic | 0.5-1 second |

### Async Processing

With an async job backend (the default is `:fiber`), extraction happens in the background. The `:fiber` backend does this only inside an `Async` reactor; elsewhere `remember` waits for the extraction:

```ruby
HTM.configure do |config|
  config.proposition.enabled = true
  config.job.backend = :fiber  # or :active_job, :sidekiq, :thread; :inline runs it synchronously
end

# Inside an Async reactor this returns immediately, propositions created async
node_id = htm.remember("Complex content...")
```

### Storage Impact

Proposition extraction increases storage:

- Original node: 1 record
- Propositions: 3-10 additional records (typical)
- Each proposition gets its own embedding (see [Embeddings and Tags of Propositions](#embeddings-and-tags-of-propositions) for the calls this takes)

## Best Practices

### When to Use Propositions

**Good use cases:**
- Dense factual content (Wikipedia, documentation)
- Complex statements with multiple facts
- Content that will be queried for specific facts

**Less suitable:**
- Simple, atomic statements
- Conversation turns stored one at a time: HTM cannot find the turns before one (see [Context for the Extractor](#context-for-the-extractor)), so a turn that only refers back ("we did that") yields little

### Quality Tuning

Use a capable model for better extraction:

```ruby
# Higher quality (slower, costs more)
config.proposition.provider = :openai
config.proposition.model = 'gpt-4o'

# Balanced (faster, local)
config.proposition.provider = :lms
config.proposition.model = 'google/gemma-3-4b'
```

### Selective Extraction

Enable/disable per operation if needed:

```ruby
# Temporarily disable for specific content
original_setting = HTM.config.proposition.enabled
HTM.config.proposition.enabled = false
htm.remember("Simple fact that doesn't need decomposition.")
HTM.config.proposition.enabled = original_setting
```

## Command Line

```bash
# Rebuild all propositions (deletes every proposition node and extracts them again)
htm db rebuild_propositions

# Extract propositions from nodes that have none yet
htm enrich process_propositions

# Break text into propositions without storing them (--remember stores each one)
htm propositions "Ruby 3.3 introduced YJIT improvements and the Prism parser."
```

## Related Documentation

- [Adding Memories](adding-memories.md) - Core memory operations
- [Search Strategies](search-strategies.md) - Querying memories
- [Tags](tags.md) - Hierarchical tagging (propositions get tags too)
- [Named Entities](entities.md) - Who and what a memory is about (propositions inherit them)
- [API Reference: PropositionService](../api/yard/HTM/PropositionService.md)
