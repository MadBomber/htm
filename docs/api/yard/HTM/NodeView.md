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
### `configured_entity_type!(type, types = HTM.config.entity_types)` <a id="method-c-configured_entity_type-21"></a> <a id="configured_entity_type!-class_method"></a>
Checks the type of an entity a caller creates
- **`@param`** `type` [String, Symbol]
- **`@param`** `types` [Array<String>] the configured types
- **`@raise`** [HTM::EntityError] listing the configured types, unless it is one of them
- **`@return`** [String, Symbol] +type+

### `deleted_entries(limit:)` <a id="method-c-deleted_entries"></a> <a id="deleted_entries-class_method"></a>
Soft-deleted nodes, newest deletions first, with truncated content

### `embedding_state(dimension)` <a id="method-c-embedding_state"></a> <a id="embedding_state-class_method"></a>
Not documented.

### `entities_by_node(node_ids)` <a id="method-c-entities_by_node"></a> <a id="entities_by_node-class_method"></a>
The entities each node mentions, as [{ id:, name:, type: }] by name: the
canonical entity for every mention, whatever name the node uses
- **`@param`** `node_ids` [Array<Integer>]
- **`@return`** [Hash{Integer => Array<Hash>}] node id => entities; [] for a node without any

### `entities_of(id)` <a id="method-c-entities_of"></a> <a id="entities_of-class_method"></a>
The entities node `id` mentions, as [{ id:, name:, type: }]

### `entities_view(entities)` <a id="method-c-entities_view"></a> <a id="entities_view-class_method"></a>
HTM#entities' summaries, each as entity_view

### `entity_brief(entity)` <a id="method-c-entity_brief"></a> <a id="entity_brief-class_method"></a>
An entity as every command and tool echoes the one it is about
- **`@param`** `entity` [HTM::Models::Entity]
- **`@return`** [Hash] { id:, name:, type: }

### `entity_options(filters)` <a id="method-c-entity_options"></a> <a id="entity_options-class_method"></a>
The entity filters among `filters`, for HTM#recall: those given, a blank one
(nil, "", []) counting as not given

### `entity_report_view(report)` <a id="method-c-entity_report_view"></a> <a id="entity_report_view-class_method"></a>
HTM#entity_report's answer with times as ISO8601 strings: { entity:
(entity_view), counts: { nodes:, deleted_nodes:, mentions: },
    related: (related_entities_view), nodes: [{ id:, content:, mentioned_as:,
    occurred_at:, occurred_until:, valid_from:, valid_until:, created_at:,
    epistemic_status:, confidence: }] }

### `entity_type!(type)` <a id="method-c-entity_type-21"></a> <a id="entity_type!-class_method"></a>
Checks an entity type a caller filters or looks up by
- **`@param`** `type` [String, Symbol, Array, nil] one type, several in an Array or separated by commas
- **`@raise`** [HTM::EntityError] listing the known types, for one that is neither configured nor stored
- **`@return`** [String, Symbol, Array, nil] +type+

### `entity_type_names(type)` <a id="method-c-entity_type_names"></a> <a id="entity_type_names-class_method"></a>
- **`@return`** [Array<String>] the types in a type argument: "person,organization" => ["person", "organization"]

### `entity_view(entity)` <a id="method-c-entity_view"></a> <a id="entity_view-class_method"></a>
An entity summary or report entry (HTM#entity, HTM#entities) with its times as
ISO8601 strings: { id:, name:, type:, description:, aliases:, mention_count:,
first_seen_at:, last_seen_at: }

### `event_time(node)` <a id="method-c-event_time"></a> <a id="event_time-class_method"></a>
When a node's event happened and how long its state held

### `find_node!(id)` <a id="method-c-find_node-21"></a> <a id="find_node!-class_method"></a>
The Node with the given id, soft-deleted or not
- **`@raise`** [HTM::NotFoundError] when there is no such node

### `first_mention_view(answer)` <a id="method-c-first_mention_view"></a> <a id="first_mention_view-class_method"></a>
HTM#first_mention's answer with times as ISO8601 strings

### `history_view(history)` <a id="method-c-history_view"></a> <a id="history_view-class_method"></a>
One history with its entries' times as ISO8601 strings

### `iso_time(value)` <a id="method-c-iso_time"></a> <a id="iso_time-class_method"></a>
- **`@return`** [String, Object] a Time or Date as ISO8601, any other value as it is

### `iso_values(entry)` <a id="method-c-iso_values"></a> <a id="iso_values-class_method"></a>
`entry` (a Hash, or nil) with its Time and Date values as ISO8601 strings

### `knowledge(node)` <a id="method-c-knowledge"></a> <a id="knowledge-class_method"></a>
How a node is known: its epistemic status, confidence, the nodes it rests on
(evidence) and the nodes it conflicts with

### `known_entity_types()` <a id="method-c-known_entity_types"></a> <a id="known_entity_types-class_method"></a>
- **`@return`** [Array<String>] the entity types a caller may name when reading: the configured
ones, then any other type a stored entity has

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

### `node_summaries(nodes, content_limit: nil)` <a id="method-c-node_summaries"></a> <a id="node_summaries-class_method"></a>
node_summary for a list of nodes, their entities read in one query

### `node_summary(node, content_limit: nil)` <a id="method-c-node_summary"></a> <a id="node_summary-class_method"></a>
A node as id/content/tags/entities/occurred_at/created_at; content_limit
truncates content. Reading the entities costs a query: for a list of nodes use
node_summaries.

### `node_summary_with(node, entities, content_limit: nil)` <a id="method-c-node_summary_with"></a> <a id="node_summary_with-class_method"></a>
node_summary with the node's entities ([{ id:, name:, type: }]) given

### `node_with_tags(id)` <a id="method-c-node_with_tags"></a> <a id="node_with_tags-class_method"></a>
The Node (tags loaded) with the given id, or nil

### `nodes_with_tags(ids)` <a id="method-c-nodes_with_tags"></a> <a id="nodes_with_tags-class_method"></a>
The active nodes with the given ids, their tags loaded in one query, in the
order of the ids
- **`@param`** `ids` [Array<Integer>]
- **`@return`** [Array<HTM::Models::Node>]

### `normalized_timeframe(text)` <a id="method-c-normalized_timeframe"></a> <a id="normalized_timeframe-class_method"></a>
A timeframe argument for a search without a query, normalized to nil, a Range
or an Array of Ranges
- **`@raise`** [ArgumentError] for 'auto', which needs a query

### `recall_entries(rows)` <a id="method-c-recall_entries"></a> <a id="recall_entries-class_method"></a>
Raw recall rows as result entries with tags, entities, metadata and how each
is known (epistemic_status, confidence, evidence); rows whose node is gone are
dropped. Earlier states from include_history keep their status and history
note.

### `recall_entry(row, node, entities)` <a id="method-c-recall_entry"></a> <a id="recall_entry-class_method"></a>
One recall result: `node`'s columns and entities with `row`'s content, scores
and history note, and its explain hash (string keys, see
HTM::LongTermMemory::SearchExplanation) when the recall was explained

### `recall_log_entries(entries)` <a id="method-c-recall_log_entries"></a> <a id="recall_log_entries-class_method"></a>
Recall log entries (HTM::RecallLog.recent, .for_node) with their times as
ISO8601 strings: { id:, query:, strategy:, filters:, robot_id:, robot:,
results: [{ 'id' =>, 'score' => }], node_ids:, result_count:, created_at: },
and rank: and score: for the entries of HTM::RecallLog.for_node

### `recall_options(limit:, strategy:, **filters)` <a id="method-c-recall_options"></a> <a id="recall_options-class_method"></a>
Keyword options for HTM#recall (raw rows); `filters` are the optional
timeframe:, metadata:, query_tags:, with_relevance:, time_axis: (event or
recorded), as_of: (ISO8601 or natural language), include_history:, status:
(epistemic statuses), min_confidence:, explain: (true to get each row's
'explain' hash) and the entity filters entity:, entities:, entity_match: and
entity_type:

### `recall_score(row)` <a id="method-c-recall_score"></a> <a id="recall_score-class_method"></a>
Not documented.

### `related_entities_view(related)` <a id="method-c-related_entities_view"></a> <a id="related_entities_view-class_method"></a>
HTM#related_entities' rows: [{ id:, name:, type:, weight: }]

### `related_entries(node_id, limit:, min_weight:)` <a id="method-c-related_entries"></a> <a id="related_entries-class_method"></a>
Nodes linked to `node_id` in the relationship graph, strongest first

### `robot_entries(limit:)` <a id="method-c-robot_entries"></a> <a id="robot_entries-class_method"></a>
The robots sharing memory, most recently active first

### `robot_entry(robot)` <a id="method-c-robot_entry"></a> <a id="robot_entry-class_method"></a>
A robot as id/name/node_count/created_at/last_active

### `tag_names(node)` <a id="method-c-tag_names"></a> <a id="tag_names-class_method"></a>
Names of a node's tags

### `timeframe_input(text)` <a id="method-c-timeframe_input"></a> <a id="timeframe_input-class_method"></a>
Converts a timeframe argument to what HTM#recall accepts: blank is no filter,
"auto" extracts it from the query, and anything else is read by HTM::Timeframe
as the Ruby API reads it ("last week", an ISO8601 date for that whole day,
"start..end" through the end day)
- **`@param`** `text` [String, nil]
- **`@return`** [String, Symbol, nil]

### `timeframe_span(text)` <a id="method-c-timeframe_span"></a> <a id="timeframe_span-class_method"></a>
A timeframe argument as a single Range spanning every window, or nil

### `timeline_view(histories)` <a id="method-c-timeline_view"></a> <a id="timeline_view-class_method"></a>
HTM#timeline's histories with times as ISO8601 strings

### `unlisted_entity_type!(names, types, list, hint = '')` <a id="method-c-unlisted_entity_type-21"></a> <a id="unlisted_entity_type!-class_method"></a>
- **`@param`** `names` [Array<String>] entity types a caller named
- **`@param`** `types` [Array<String>] the types allowed, +list+ saying which those are
- **`@raise`** [HTM::EntityError] naming the first of +names+ that is not among +types+

### `working_memory_entries(robot)` <a id="method-c-working_memory_entries"></a> <a id="working_memory_entries-class_method"></a>
A robot's working memory entries, most recently remembered first

### `working_memory_entry(robot_node, entities)` <a id="method-c-working_memory_entry"></a> <a id="working_memory_entry-class_method"></a>
Not documented.
