# Module HTM::Admin::MemoryCommands <a id="module-HTM-Admin-MemoryCommands"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/admin/memory_commands.rb, lib/htm/admin/memory_commands/edit.rb, lib/htm/admin/memory_commands/text.rb, lib/htm/admin/memory_commands/search.rb, lib/htm/admin/memory_commands/entities.rb, lib/htm/admin/memory_commands/tag_search.rb, lib/htm/admin/memory_commands/entity_lines.rb, lib/htm/admin/memory_commands/working_memory.rb |

The commands that work on memory itself from the command line: recall,
remember, show, forget, restore, tag, the working memory, tag searches and
entities (htm recall, htm remember, htm wm ..., htm tags search, htm entities
..., ...).

The module functions parse command-line input; the Console classes under it
run the commands against a terminal and a robot's memory and print text, or
JSON with json: true.

## Constants
### `DEFAULT_ROBOT` <a id="constant-DEFAULT_ROBOT"></a> <a id="DEFAULT_ROBOT-constant"></a>
The robot the command line remembers and recalls as, unless --robot or
HTM_ROBOT_NAME names another

### `PREVIEW_LENGTH` <a id="constant-PREVIEW_LENGTH"></a> <a id="PREVIEW_LENGTH-constant"></a>
Characters of content a result shows unless --full

## Public Class Methods
### `cutoff(days:, before: nil)` <a id="method-c-cutoff"></a> <a id="cutoff-class_method"></a>
- **`@raise`** [ArgumentError] for an unparseable +before+
- **`@return`** [Time] the purge cutoff: +before+ (ISO8601) when given, else +days+ ago

### `id_list(ids)` <a id="method-c-id_list"></a> <a id="id_list-class_method"></a>
"#12, #15"

### `json_value(text)` <a id="method-c-json_value"></a> <a id="json_value-class_method"></a>
Not documented.

### `knowledge(status, confidence)` <a id="method-c-knowledge"></a> <a id="knowledge-class_method"></a>
How a memory is known, as printed: "stated", "inferred 0.60"; nil without a
status

### `log_to_stderr!(level = Logger::WARN)` <a id="method-c-log_to_stderr-21"></a> <a id="log_to_stderr!-class_method"></a>
Send HTM's and RubyLLM's logging to $stderr so it never mixes with a command's
output: warnings only unless `level` says otherwise

### `parse_metadata(pairs)` <a id="method-c-parse_metadata"></a> <a id="parse_metadata-class_method"></a>
Metadata from --metadata key:value pairs. A value that reads as JSON (2, true,
null, "x", [1]) becomes that value, so it matches the type stored in the node;
anything else stays a string.
- **`@param`** `pairs` [Hash{String => String}, nil]
- **`@return`** [Hash{String => Object}]

### `plural(count, noun)` <a id="method-c-plural"></a> <a id="plural-class_method"></a>
- **`@return`** [String] "3 nodes", "1 node"

### `preview(content, length = PREVIEW_LENGTH)` <a id="method-c-preview"></a> <a id="preview-class_method"></a>
- **`@return`** [String] +content+ on one line, cut to +length+ characters

### `read_input(input)` <a id="method-c-read_input"></a> <a id="read_input-class_method"></a>
Not documented.

### `read_text(words, input: $stdin)` <a id="method-c-read_text"></a> <a id="read_text-class_method"></a>
The text a command works on: its words joined by spaces, or `input` (stdin)
when there are none or the only one is "-"
- **`@raise`** [HTM::Admin::Error] when there is no text

### `robot_name(name = nil)` <a id="method-c-robot_name"></a> <a id="robot_name-class_method"></a>
- **`@return`** [String] +name+, else HTM_ROBOT_NAME, else DEFAULT_ROBOT

### `short_time(iso)` <a id="method-c-short_time"></a> <a id="short_time-class_method"></a>
- **`@return`** [String] an ISO8601 time as "YYYY-MM-DD HH:MM", or "-"
