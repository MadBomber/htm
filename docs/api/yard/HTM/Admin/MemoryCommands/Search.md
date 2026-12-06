# Class HTM::Admin::MemoryCommands::Search <a id="class-HTM-Admin-MemoryCommands-Search"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::Admin::MemoryCommands::Base](Base.md) |
| **Defined in** | lib/htm/admin/memory_commands/search.rb |

Commands that read memory: recall (search), show, related, propositions, stats
and the robots sharing memory

**`@example`**
```ruby
HTM::Admin::MemoryCommands::Search.new(json: true).recall("pgvector", strategy: "hybrid")
```

## Constants
### `ROBOT_ROW` <a id="constant-ROBOT_ROW"></a> <a id="ROBOT_ROW-constant"></a>
One line of the robots table

### `STRATEGIES` <a id="constant-STRATEGIES"></a> <a id="STRATEGIES-constant"></a>
Not documented.

## Public Class Methods
### `strategy!(strategy)` <a id="method-c-strategy-21"></a> <a id="strategy!-class_method"></a>
- **`@raise`** [ArgumentError] unless it is one of STRATEGIES
- **`@return`** [Symbol] +strategy+ as a Symbol

## Public Instance Methods
### `entity_timeline(name, type: nil, depth: HTM::Timeline::MAX_DEPTH)` <a id="method-i-entity_timeline"></a> <a id="entity_timeline-instance_method"></a>
The history of an entity: its latest memories and the states they replaced, in
time order
- **`@param`** `name` [String] the entity's name, alias or id
- **`@param`** `type` [String, nil] its type, for a name several types share
- **`@param`** `depth` [Integer] links to follow at most
- **`@raise`** [HTM::NotFoundError, HTM::Admin::Error] for an unknown or shared name
- **`@return`** [Hash] { entity: { id:, name:, type: }, count:, histories: } (see HTM#timeline)

### `first_mention(query, strategy: 'fulltext', limit: 50, timeframe: nil)` <a id="method-i-first_mention"></a> <a id="first_mention-instance_method"></a>
When was `query` first mentioned, and can memory establish it?
- **`@param`** `query` [String]
- **`@param`** `strategy` [String] vector, fulltext or hybrid
- **`@param`** `limit` [Integer] matches to judge
- **`@param`** `timeframe` [String, nil] as for recall
- **`@raise`** [ArgumentError] for an unknown strategy
- **`@return`** [Hash] see HTM#first_mention, times as ISO8601

### `propositions(text)` <a id="method-i-propositions"></a> <a id="propositions-instance_method"></a>
Break `text` into atomic propositions with the configured LLM
- **`@return`** [Hash] { count:, propositions:, node_ids: [] }

### `recall(query, strategy: 'hybrid', limit: 10, **filters)` <a id="method-i-recall"></a> <a id="recall-instance_method"></a>
Search memory. Found memories join the robot's working memory.
- **`@param`** `query` [String]
- **`@param`** `strategy` [String] vector, fulltext or hybrid
- **`@param`** `filters` [Hash] limit:, timeframe:, metadata:, query_tags:, with_relevance:,
time_axis: (event or recorded), as_of: (a moment the memories were true at),
include_history: (follow each result with the states it replaced),
status: (epistemic statuses to keep), min_confidence:, and the entity filters
entities: (names, aliases or ids), entity_match: (any or all), entity_type:
- **`@raise`** [ArgumentError] for an unknown strategy or a bad timeframe
- **`@raise`** [HTM::Admin::Error] for an entity_type no entity has
- **`@return`** [Hash] { query:, strategy:, robot_name:, count:, results: }

### `related(node_id, limit: 10, min_weight: 0.0)` <a id="method-i-related"></a> <a id="related-instance_method"></a>
Nodes linked to `node_id` in the relationship graph, strongest first
- **`@return`** [Hash] { node_id:, count:, related: }

### `remember_propositions(text)` <a id="method-i-remember_propositions"></a> <a id="remember_propositions-instance_method"></a>
Break `text` into atomic propositions and store each one as its own memory
- **`@return`** [Hash] { count:, propositions:, node_ids: }

### `robots(limit: 50)` <a id="method-i-robots"></a> <a id="robots-instance_method"></a>
The robots sharing memory, most recently active first
- **`@return`** [Hash] { count:, robots: }

### `show(node_id)` <a id="method-i-show"></a> <a id="show-instance_method"></a>
Print one node in full, soft-deleted or not
- **`@raise`** [HTM::NotFoundError] when there is no such node
- **`@return`** [Hash] the node's details (NodeView.node_detail) and source_file

### `stats()` <a id="method-i-stats"></a> <a id="stats-instance_method"></a>
Counts across all of memory (NodeView.memory_statistics), with the entity
counts (EntityCommands.counts) as entities:
- **`@return`** [Hash]

### `timeline(subject, strategy: 'fulltext', limit: 5, depth: HTM::Timeline::MAX_DEPTH)` <a id="method-i-timeline"></a> <a id="timeline-instance_method"></a>
The history of a memory: its states and the changes between them
- **`@param`** `subject` [String] a node id, or a query whose top matches seed the histories
- **`@param`** `strategy` [String] vector, fulltext or hybrid (for a query)
- **`@param`** `limit` [Integer] matches to seed from
- **`@param`** `depth` [Integer] links to follow at most
- **`@raise`** [ArgumentError] for an unknown strategy
- **`@raise`** [HTM::NotFoundError] for an unknown node id
- **`@return`** [Hash] { subject:, count:, histories: } (see HTM#timeline)
