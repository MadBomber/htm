# Module HTM::Robots::NodeBrief <a id="module-HTM-Robots-NodeBrief"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/robots/node_brief.rb |

How a team shows memories to its robot: one entry per node with how it is
known, when it happened, how often it was recalled (used) and stated (said),
its tags and its content on one line.

**`@example`**
```ruby
HTM::Robots::NodeBrief.lines([12, 15])
# => "- id 12 (stated, occurred 2026-03-01, used 2x, said 3x, tags: db)\n  We use pgvector\n..."
```

## Constants
### `CONTENT_LENGTH` <a id="constant-CONTENT_LENGTH"></a> <a id="CONTENT_LENGTH-constant"></a>
Characters of content an entry shows

## Public Class Methods
### `day(time)` <a id="method-c-day"></a> <a id="day-class_method"></a>
- **`@return`** [String, nil] "YYYY-MM-DD"

### `entry(node)` <a id="method-c-entry"></a> <a id="entry-class_method"></a>
"- id 12 (stated, occurred 2026-03-01, used 2x, said 3x, tags: a, b)n
content"

### `knowledge_label(node)` <a id="method-c-knowledge_label"></a> <a id="knowledge_label-class_method"></a>
How the node is known: "stated", "inferred, confidence 0.60", ...

### `lines(ids)` <a id="method-c-lines"></a> <a id="lines-class_method"></a>
- **`@param`** `ids` [Array<Integer>] the nodes, listed in id order
- **`@return`** [String] one entry per node

### `time_label(node)` <a id="method-c-time_label"></a> <a id="time_label-class_method"></a>
When the node's event happened and, when different, when it was recorded
