# Module HTM::Admin::MemoryCommands::EntityLines <a id="module-HTM-Admin-MemoryCommands-EntityLines"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/admin/memory_commands/entity_lines.rb |

The lines the entity commands print: each function turns an entity view (as
NodeView builds it) into text.

**`@example`**
```ruby
HTM::Admin::MemoryCommands::EntityLines.label({ name: "Alice Chen", type: "person" })
# => "Alice Chen (person)"
```

## Constants
### `HEADING` <a id="constant-HEADING"></a> <a id="HEADING-constant"></a>
The list's heading line

### `ROW` <a id="constant-ROW"></a> <a id="ROW-constant"></a>
One line of the entity list

## Public Class Methods
### `entry_lines(entry)` <a id="method-c-entry_lines"></a> <a id="entry_lines-class_method"></a>
The entity lines under a node's heading: who it mentions, and (in a report)
under which names
- **`@param`** `entry` [Hash] a node or result entry
- **`@return`** [Array<String>]

### `forget_question(entity, count)` <a id="method-c-forget_question"></a> <a id="forget_question-class_method"></a>
"Soft delete 3 nodes mentioning Alice Chen (person)? `htm restore ID` brings
each one back."

### `full_label(entity)` <a id="method-c-full_label"></a> <a id="full_label-class_method"></a>
- **`@return`** [String] "Alice Chen (person, #7)"

### `label(entity)` <a id="method-c-label"></a> <a id="label-class_method"></a>
- **`@return`** [String] "Alice Chen (person)"

### `list(names)` <a id="method-c-list"></a> <a id="list-class_method"></a>
- **`@return`** [String, nil] the names joined by commas, or nil when there are none

### `memories(count)` <a id="method-c-memories"></a> <a id="memories-class_method"></a>
- **`@return`** [String] "1 memory", "3 memories"

### `names(entities)` <a id="method-c-names"></a> <a id="names-class_method"></a>
- **`@return`** [String, nil] "Alice Chen (person), Globex (organization)", or nil when there are none

### `pairs(entity)` <a id="method-c-pairs"></a> <a id="pairs-class_method"></a>
An entity's details as "label" => value pairs, blanks left out
- **`@param`** `entity` [Hash] an entity view
- **`@return`** [Hash{String => String}]

### `related(related)` <a id="method-c-related"></a> <a id="related-class_method"></a>
The entities named with an entity: "       4  Globex (organization)" each
- **`@param`** `related` [Array<Hash>] { name:, type:, weight: }
- **`@return`** [Array<String>]

### `report_pairs(report)` <a id="method-c-report_pairs"></a> <a id="report_pairs-class_method"></a>
A report's details: the entity's, then what is stored about it
- **`@param`** `report` [Hash] an entity report view
- **`@return`** [Hash{String => String}]

### `row(entity)` <a id="method-c-row"></a> <a id="row-class_method"></a>
"     7        12  person          2026-03-01 09:00  Alice Chen (Dr. Chen)"

### `table(entities)` <a id="method-c-table"></a> <a id="table-class_method"></a>
The entity list: a heading line and one line per entity
- **`@param`** `entities` [Array<Hash>] entity views
- **`@return`** [Array<String>]
