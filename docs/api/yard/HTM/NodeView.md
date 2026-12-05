# Module HTM::NodeView <a id="module-HTM-NodeView"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/node_view.rb |

Plain-Hash views of memory (nodes, recall results, statistics) and the
conversion of user-supplied search arguments, shared by the MCP tools and the
htm command line so both report the same shapes.

Every method is a module function: call it as HTM::NodeView.node_detail(node)
or include the module to get them as private instance methods.

## Constants
### `SCORE_KEYS` <a id="constant-SCORE_KEYS"></a> <a id="SCORE_KEYS-constant"></a>
Score columns of a recall row, by strategy: hybrid, vector, fulltext

## Public Class Methods
### `deleted_entries(limit:)` <a id="method-c-deleted_entries"></a> <a id="deleted_entries-class_method"></a>
Soft-deleted nodes, newest deletions first, with truncated content

### `embedding_state(dimension)` <a id="method-c-embedding_state"></a> <a id="embedding_state-class_method"></a>
Not documented.

### `event_time(node)` <a id="method-c-event_time"></a> <a id="event_time-class_method"></a>
When a node's event happened and how long its state held

### `find_node!(id)` <a id="method-c-find_node-21"></a> <a id="find_node!-class_method"></a>
The Node with the given id, soft-deleted or not
- **`@raise`** [HTM::NotFoundError] when there is no such node

### `first_mention_view(answer)` <a id="method-c-first_mention_view"></a> <a id="first_mention_view-class_method"></a>
HTM#first_mention's answer with times as ISO8601 strings

### `history_view(history)` <a id="method-c-history_view"></a> <a id="history_view-class_method"></a>
One history with its entries' times as ISO8601 strings

### `iso_range(text)` <a id="method-c-iso_range"></a> <a id="iso_range-class_method"></a>
Not documented.

### `iso_time(value)` <a id="method-c-iso_time"></a> <a id="iso_time-class_method"></a>
- **`@return`** [String, Object] a Time or Date as ISO8601, any other value as it is

### `iso_values(entry)` <a id="method-c-iso_values"></a> <a id="iso_values-class_method"></a>
`entry` (a Hash, or nil) with its Time and Date values as ISO8601 strings

### `knowledge(node)` <a id="method-c-knowledge"></a> <a id="knowledge-class_method"></a>
How a node is known: its epistemic status, confidence, the nodes it rests on
(evidence) and the nodes it conflicts with

### `link_entries(id)` <a id="method-c-link_entries"></a> <a id="link_entries-class_method"></a>
The node_links rows touching node `id`, oldest first

### `memory_statistics()` <a id="method-c-memory_statistics"></a> <a id="memory_statistics-class_method"></a>
Node, tag, robot, file and relationship counts across all of memory (Node's
dataset excludes deleted nodes, so its count is the active ones)

### `metadata_of(node)` <a id="method-c-metadata_of"></a> <a id="metadata_of-class_method"></a>
A node's metadata as a plain Hash

### `node_detail(node)` <a id="method-c-node_detail"></a> <a id="node_detail-class_method"></a>
Everything about a node except its embedding vector

### `node_status(node)` <a id="method-c-node_status"></a> <a id="node_status-class_method"></a>
current, superseded, merged, archived or deleted (see HTM::Timeline)

### `node_summary(node, content_limit: nil)` <a id="method-c-node_summary"></a> <a id="node_summary-class_method"></a>
A node as id/content/tags/occurred_at/created_at; content_limit truncates
content

### `node_with_tags(id)` <a id="method-c-node_with_tags"></a> <a id="node_with_tags-class_method"></a>
The Node (tags loaded) with the given id, or nil

### `normalized_timeframe(text)` <a id="method-c-normalized_timeframe"></a> <a id="normalized_timeframe-class_method"></a>
A timeframe argument for a search without a query, normalized to nil, a Range
or an Array of Ranges
- **`@raise`** [ArgumentError] for 'auto', which needs a query

### `recall_entries(rows)` <a id="method-c-recall_entries"></a> <a id="recall_entries-class_method"></a>
Raw recall rows as result entries with tags, metadata and how each is known
(epistemic_status, confidence, evidence); rows whose node is gone are dropped.
Earlier states from include_history keep their status and history note.

### `recall_entry(row, node)` <a id="method-c-recall_entry"></a> <a id="recall_entry-class_method"></a>
One recall result: `node`'s columns with `row`'s content, scores and history
note

### `recall_options(limit:, strategy:, **filters)` <a id="method-c-recall_options"></a> <a id="recall_options-class_method"></a>
Keyword options for HTM#recall (raw rows); `filters` are the optional
timeframe:, metadata:, query_tags:, with_relevance:, time_axis: (event or
recorded), as_of: (ISO8601 or natural language), include_history:, status:
(epistemic statuses) and min_confidence:

### `recall_score(row)` <a id="method-c-recall_score"></a> <a id="recall_score-class_method"></a>
Not documented.

### `related_entries(node_id, limit:, min_weight:)` <a id="method-c-related_entries"></a> <a id="related_entries-class_method"></a>
Nodes linked to `node_id` in the relationship graph, strongest first

### `robot_entries(limit:)` <a id="method-c-robot_entries"></a> <a id="robot_entries-class_method"></a>
The robots sharing memory, most recently active first

### `robot_entry(robot)` <a id="method-c-robot_entry"></a> <a id="robot_entry-class_method"></a>
A robot as id/name/node_count/created_at/last_active

### `tag_names(node)` <a id="method-c-tag_names"></a> <a id="tag_names-class_method"></a>
Names of a node's tags

### `timeframe_input(text)` <a id="method-c-timeframe_input"></a> <a id="timeframe_input-class_method"></a>
Converts a timeframe argument to what HTM#recall accepts: "auto" extracts it
from the query, "start..end" is an ISO8601 range, an ISO8601 date or time
means since then, anything else is natural language ("today", "last week",
"few days ago", ...)
- **`@raise`** [ArgumentError] for an unparseable ISO8601 value

### `timeframe_span(text)` <a id="method-c-timeframe_span"></a> <a id="timeframe_span-class_method"></a>
A timeframe argument as a single Range spanning every window, or nil

### `timeline_view(histories)` <a id="method-c-timeline_view"></a> <a id="timeline_view-class_method"></a>
HTM#timeline's histories with times as ISO8601 strings

### `working_memory_entries(robot)` <a id="method-c-working_memory_entries"></a> <a id="working_memory_entries-class_method"></a>
A robot's working memory entries, most recently remembered first

### `working_memory_entry(robot_node)` <a id="method-c-working_memory_entry"></a> <a id="working_memory_entry-class_method"></a>
Not documented.
