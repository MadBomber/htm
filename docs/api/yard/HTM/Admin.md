# Module HTM::Admin <a id="module-HTM-Admin"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/admin.rb, lib/htm/admin/tag_graph.rb, lib/htm/admin/yard_docs.rb, lib/htm/admin/entity_graph.rb, lib/htm/admin/tag_commands.rb, lib/htm/admin/file_commands.rb, lib/htm/admin/enrich_commands.rb, lib/htm/admin/entity_commands.rb, lib/htm/admin/memory_commands.rb, lib/htm/admin/database_commands.rb, lib/htm/admin/memory_commands/edit.rb, lib/htm/admin/memory_commands/text.rb, lib/htm/admin/memory_commands/search.rb, lib/htm/admin/memory_commands/entities.rb, lib/htm/admin/memory_commands/tag_search.rb, lib/htm/admin/memory_commands/entity_lines.rb, lib/htm/admin/memory_commands/working_memory.rb |

Operational commands behind the htm command line (lib/htm/cli/*.rb).

Each command is a thin wrapper that parses its arguments and calls one method
here. The methods write their report to `out` and read any confirmation from
`input`, so they run the same from the command line, a console or a test.

**`@example`**
```ruby
require "htm/admin"
HTM::Admin::DatabaseCommands.stats
```

## Constants
### `PROGRESS_FORMAT` <a id="constant-PROGRESS_FORMAT"></a> <a id="PROGRESS_FORMAT-constant"></a>
Not documented.

## Public Class Methods
### `aborted(out)` <a id="method-c-aborted"></a> <a id="aborted-class_method"></a>
Report an aborted command
- **`@param`** `out` [IO]
- **`@return`** [nil]

### `cancelled(out)` <a id="method-c-cancelled"></a> <a id="cancelled-class_method"></a>
Report a cancelled command
- **`@param`** `out` [IO]
- **`@return`** [nil]

### `confirmed?(prompt, input: $stdin, out: $stdout)` <a id="method-c-confirmed-3F"></a> <a id="confirmed?-class_method"></a>
Print `prompt` and read one line; true only when the answer is "yes"
- **`@param`** `prompt` [String]
- **`@param`** `input` [IO] Where the answer is read from
- **`@param`** `out` [IO] Where the prompt is written
- **`@return`** [Boolean]

### `connect!()` <a id="method-c-connect-21"></a> <a id="connect!-class_method"></a>
Connect to the configured HTM database (no-op when already connected)

### `each_by_id(dataset, batch_size: 100)` <a id="method-c-each_by_id"></a> <a id="each_by_id-class_method"></a>
Yield each record of `dataset` in id order, fetching `batch_size` at a time by
keyset (id > last id seen).

Not Sequel's paged_each: that holds one transaction open for the whole loop,
so hours of LLM enrichment stayed uncommitted (and rolled back on any crash).
Keyset paging also survives a block that removes records from `dataset`
(filling in the very column it filters on), which OFFSET paging would skip.
- **`@param`** `dataset` [Sequel::Dataset] a dataset of rows with an +id+ column
- **`@param`** `batch_size` [Integer]
- **`@return`** [void]
- **`@yieldparam`** `record` [Sequel::Model]

### `each_with_progress(dataset, title, out: $stdout)` <a id="method-c-each_with_progress"></a> <a id="each_with_progress-class_method"></a>
Yield each record of `dataset` under a ruby-progressbar bar with an ETA. A
record whose block raises is counted as failed and logged on the bar; the rest
carry on. Each record's changes commit as the block finishes them (see
each_by_id).
- **`@param`** `dataset` [Sequel::Dataset]
- **`@param`** `title` [String] Progress bar title
- **`@param`** `out` [IO]
- **`@return`** [Hash] { ok: Integer, failed: Integer }
- **`@yieldparam`** `record` [Sequel::Model]
- **`@yieldparam`** `bar` [ProgressBar::Base] For warnings (bar.log)

### `embed!(node)` <a id="method-c-embed-21"></a> <a id="embed!-class_method"></a>
Generate and store `node`'s embedding
- **`@param`** `node` [HTM::Models::Node]
- **`@return`** [HTM::Models::Node]

### `embed_reporting!(node, warn)` <a id="method-c-embed_reporting-21"></a> <a id="embed_reporting!-class_method"></a>
Embed `node`, reporting a failure through `warn` instead of raising
- **`@param`** `node` [HTM::Models::Node]
- **`@param`** `warn` [#call] Receives a warning message

### `extract_propositions!(node, robot, warn: ->(_message) {})` <a id="method-c-extract_propositions-21"></a> <a id="extract_propositions!-class_method"></a>
Extract `node`'s propositions and store each as a proposition node linked to
`robot`, with its own embedding; text already stored is skipped as the
background job skips it (GeneratePropositionsJob.store_proposition). The
propositions then inherit the entities `node` mentions, as they do after the
job. An embedding failure is reported through `warn` and does not stop the
rest.
- **`@param`** `node` [HTM::Models::Node] The source node
- **`@param`** `robot` [HTM::Models::Robot] Robot the proposition nodes are linked to
- **`@param`** `warn` [#call] Receives a warning message
- **`@return`** [Integer] Proposition nodes created or revived

### `percentage(part, whole)` <a id="method-c-percentage"></a> <a id="percentage-class_method"></a>
- **`@return`** [Float, Integer] +part+ as a percentage of +whole+ (one decimal), 0 when +whole+ is zero

### `print_counts(title, counts, out: $stdout)` <a id="method-c-print_counts"></a> <a id="print_counts-class_method"></a>
Print `title`, then one indented "Label: value" line per entry of `counts`
- **`@param`** `title` [String]
- **`@param`** `counts` [Hash{String => Object}] label => value, printed in order
- **`@param`** `out` [IO]
- **`@return`** [void]

### `proposition_robot(name)` <a id="method-c-proposition_robot"></a> <a id="proposition_robot-class_method"></a>
The robot proposition nodes are linked to: the first robot, or a new one named
`name`

### `say(out, line)` <a id="method-c-say"></a> <a id="say-class_method"></a>
Write `line` to `out`
- **`@return`** [nil]

### `time_ago(time, now: Time.now)` <a id="method-c-time_ago"></a> <a id="time_ago-class_method"></a>
- **`@return`** [String] How long before +now+ +time+ was, e.g. "3 hours ago"
