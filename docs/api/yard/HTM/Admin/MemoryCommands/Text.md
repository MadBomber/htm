# Module HTM::Admin::MemoryCommands::Text <a id="module-HTM-Admin-MemoryCommands-Text"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/admin/memory_commands/text.rb |

The lines the memory commands print: each function turns a result hash (as
NodeView builds it) into text, so the Console classes only decide what to
print and where.

**`@example`**
```ruby
HTM::Admin::MemoryCommands::Text.entry_lines({ tags: ["db"], evidence: [3] })
# => ["    tags: db", "    from: #3"]
```

## Constants
### `FORGOT` <a id="constant-FORGOT"></a> <a id="FORGOT-constant"></a>
The verb and closing hint of a forget report, by whether it was permanent

## Public Class Methods
### `detail_pairs(detail)` <a id="method-c-detail_pairs"></a> <a id="detail_pairs-class_method"></a>
A node's details (Search#show) as "label" => value pairs, blanks left out
- **`@return`** [Hash{String => Object}]

### `entry_lines(entry)` <a id="method-c-entry_lines"></a> <a id="entry_lines-class_method"></a>
The lines under a node's heading: its tags, entities, history note, evidence
and conflicts
- **`@param`** `entry` [Hash] a node or result entry
- **`@return`** [Array<String>]

### `first_mention_lines(answer)` <a id="method-c-first_mention_lines"></a> <a id="first_mention_lines-class_method"></a>
A first-mention answer (NodeView.first_mention_view) as lines
- **`@return`** [Array<String>]

### `forgot(result)` <a id="method-c-forgot"></a> <a id="forgot-class_method"></a>
"Forgot 2 nodes: 4, 5 (restore with: htm restore ID)"
- **`@param`** `result` [Hash] { node_ids:, permanent: }, with entity: ({ name:, type: }) when an entity was forgotten
- **`@return`** [String]

### `id_line(label, ids)` <a id="method-c-id_line"></a> <a id="id_line-class_method"></a>
- **`@return`** [String, nil] "label: #12, #15", or nil when there are no ids

### `ids(ids)` <a id="method-c-ids"></a> <a id="ids-class_method"></a>
- **`@return`** [String, nil] "#12, #15", or nil when there are no ids

### `knowledge(entry)` <a id="method-c-knowledge"></a> <a id="knowledge-class_method"></a>
How the memory in `entry` is known (see MemoryCommands.knowledge)

### `link_lines(links)` <a id="method-c-link_lines"></a> <a id="link_lines-class_method"></a>
"#12 supersedes #10 (changed: moved); ..."

### `link_phrase(entry)` <a id="method-c-link_phrase"></a> <a id="link_phrase-class_method"></a>
"#12 supersedes #10", "#10 merged into #12", "#10 archived into digest #12"

### `mention_line(entry)` <a id="method-c-mention_line"></a> <a id="mention_line-class_method"></a>
"2026-03-01 09:00  [12] stated  content"

### `proposition_line(proposition, node_id)` <a id="method-c-proposition_line"></a> <a id="proposition_line-class_method"></a>
"[12] proposition" for a stored proposition, "- proposition" otherwise

### `remembered_lines(entry)` <a id="method-c-remembered_lines"></a> <a id="remembered_lines-class_method"></a>
The lines after "Remembered node N": what it replaced, how it is known, when
it happened
- **`@param`** `entry` [Hash] Edit#remember's result
- **`@return`** [Array<String>]

### `span(from, to)` <a id="method-c-span"></a> <a id="span-class_method"></a>
Not documented.

### `state_line(entry)` <a id="method-c-state_line"></a> <a id="state_line-class_method"></a>
"[10] superseded  stated  content"

### `timeline_line(entry)` <a id="method-c-timeline_line"></a> <a id="timeline_line-class_method"></a>
"2026-03-01 09:00  [10] superseded  content" or "2026-06-01 09:00  -> #12
supersedes #10 (changed): reason"

### `validity(detail)` <a id="method-c-validity"></a> <a id="validity-class_method"></a>
"from .. until" when the node states a validity window, else nil
