# Class HTM::RecallQuery <a id="class-HTM-RecallQuery"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/request_options.rb |

The topic and keyword arguments HTM#recall was given. Knows which
LongTermMemory search to run and with what.

## Constants
### `DEFAULTS` <a id="constant-DEFAULTS"></a> <a id="DEFAULTS-constant"></a>
HTM#recall's options and their defaults

### `UNLOGGED` <a id="constant-UNLOGGED"></a> <a id="UNLOGGED-constant"></a>
Options the recall log does not keep as filters: the topic and the strategy
have columns of their own, raw and explain only shape the answer

## Attributes
### `as_of` [R] <a id="attribute-i-as_of"></a> <a id="as_of-instance_method"></a>
Returns the value of attribute as_of
- **`@return`** [Object] the current value of as_of

### `entities` [R] <a id="attribute-i-entities"></a> <a id="entities-instance_method"></a>
Returns the value of attribute entities
- **`@return`** [Object] the current value of entities

### `entity` [R] <a id="attribute-i-entity"></a> <a id="entity-instance_method"></a>
Returns the value of attribute entity
- **`@return`** [Object] the current value of entity

### `entity_match` [R] <a id="attribute-i-entity_match"></a> <a id="entity_match-instance_method"></a>
Returns the value of attribute entity_match
- **`@return`** [Object] the current value of entity_match

### `entity_type` [R] <a id="attribute-i-entity_type"></a> <a id="entity_type-instance_method"></a>
Returns the value of attribute entity_type
- **`@return`** [Object] the current value of entity_type

### `explain` [R] <a id="attribute-i-explain"></a> <a id="explain-instance_method"></a>
Returns the value of attribute explain
- **`@return`** [Object] the current value of explain

### `include_history` [R] <a id="attribute-i-include_history"></a> <a id="include_history-instance_method"></a>
Returns the value of attribute include_history
- **`@return`** [Object] the current value of include_history

### `limit` [R] <a id="attribute-i-limit"></a> <a id="limit-instance_method"></a>
Returns the value of attribute limit
- **`@return`** [Object] the current value of limit

### `metadata` [R] <a id="attribute-i-metadata"></a> <a id="metadata-instance_method"></a>
Returns the value of attribute metadata
- **`@return`** [Object] the current value of metadata

### `min_confidence` [R] <a id="attribute-i-min_confidence"></a> <a id="min_confidence-instance_method"></a>
Returns the value of attribute min_confidence
- **`@return`** [Object] the current value of min_confidence

### `query_tags` [R] <a id="attribute-i-query_tags"></a> <a id="query_tags-instance_method"></a>
Returns the value of attribute query_tags
- **`@return`** [Object] the current value of query_tags

### `raw` [R] <a id="attribute-i-raw"></a> <a id="raw-instance_method"></a>
Returns the value of attribute raw
- **`@return`** [Object] the current value of raw

### `status` [R] <a id="attribute-i-status"></a> <a id="status-instance_method"></a>
Returns the value of attribute status
- **`@return`** [Object] the current value of status

### `strategy` [R] <a id="attribute-i-strategy"></a> <a id="strategy-instance_method"></a>
Returns the value of attribute strategy
- **`@return`** [Object] the current value of strategy

### `time_axis` [R] <a id="attribute-i-time_axis"></a> <a id="time_axis-instance_method"></a>
Returns the value of attribute time_axis
- **`@return`** [Object] the current value of time_axis

### `timeframe` [R] <a id="attribute-i-timeframe"></a> <a id="timeframe-instance_method"></a>
Returns the value of attribute timeframe
- **`@return`** [Object] the current value of timeframe

### `topic` [R] <a id="attribute-i-topic"></a> <a id="topic-instance_method"></a>
Returns the value of attribute topic
- **`@return`** [Object] the current value of topic

### `with_relevance` [R] <a id="attribute-i-with_relevance"></a> <a id="with_relevance-instance_method"></a>
Returns the value of attribute with_relevance
- **`@return`** [Object] the current value of with_relevance

## Public Class Methods
### `build(topic, **options)` <a id="method-c-build"></a> <a id="build-class_method"></a>
- **`@param`** `topic` [String] Topic to search for
- **`@param`** `options` [Hash] Keyword options given to HTM#recall (see DEFAULTS)
- **`@raise`** [ValidationError] for an invalid option value
- **`@raise`** [ArgumentError] for an unknown option
- **`@return`** [RecallQuery]

### `checked(given)` <a id="method-c-checked"></a> <a id="checked-class_method"></a>
The options whose values are normalized as they are checked
- **`@param`** `given` [Hash] every recall option (see DEFAULTS)
- **`@raise`** [ValidationError] for an invalid value
- **`@return`** [Hash] time_axis:, as_of:, include_history:, status:, min_confidence:, entity_match:,
entity_type:, explain:, and raw: (true with explain: only a node hash can carry the explanation)

### `unset?(name, value)` <a id="method-c-unset-3F"></a> <a id="unset?-class_method"></a>
- **`@param`** `name` [Symbol] a recall option
- **`@param`** `value` [Object] its value in a query
- **`@return`** [Boolean] true when the value is the option's default, nil or
empty (a filter normalized to "none", like entity_type: [])

## Public Instance Methods
### `annotate(nodes)` <a id="method-i-annotate"></a> <a id="annotate-instance_method"></a>
- **`@param`** `nodes` [Array<Hash>] Nodes found by {#search}
- **`@return`** [Array<Hash>] the nodes with epistemic_status, confidence,
evidence and conflicts (raw results only; see HTM::Epistemics.annotate)

### `embedding_service()` <a id="method-i-embedding_service"></a> <a id="embedding_service-instance_method"></a>
- **`@return`** [Module, nil] HTM for semantic strategies, otherwise nil

### `entity_filters()` <a id="method-i-entity_filters"></a> <a id="entity_filters-instance_method"></a>
- **`@return`** [Hash] the entity filters: entity:, entities:, entity_match:, entity_type:

### `explain_kwargs()` <a id="method-i-explain_kwargs"></a> <a id="explain_kwargs-instance_method"></a>
- **`@return`** [Hash] explain: true when the results are to be explained, else
nothing: a search that is not explained is called as it always was

### `log(nodes, robot_id:)` <a id="method-i-log"></a> <a id="log-instance_method"></a>
Writes this recall to the recall log; nothing at all while the log is off
- **`@param`** `nodes` [Array<Hash>] the nodes this recall returns (before {#present})
- **`@param`** `robot_id` [Integer] the robot recalling
- **`@return`** [HTM::Models::RecallLog, nil] the row written, if any (see HTM::RecallLog.record)

### `log_filters()` <a id="method-i-log_filters"></a> <a id="log_filters-instance_method"></a>
- **`@return`** [Hash] the options that narrowed or reordered this recall: those
that were set (see .unset?)

### `present(nodes)` <a id="method-i-present"></a> <a id="present-instance_method"></a>
- **`@param`** `nodes` [Array<Hash>] Nodes found by {#search} (and {#with_history})
- **`@return`** [Array<Hash>, Array<String>] The nodes when raw, otherwise their
content, an earlier state prefixed with its history note

### `search(long_term_memory)` <a id="method-i-search"></a> <a id="search-instance_method"></a>
Runs the search
- **`@param`** `long_term_memory` [HTM::LongTermMemory]
- **`@return`** [Array<Hash>] Matching nodes

### `search_kwargs()` <a id="method-i-search_kwargs"></a> <a id="search_kwargs-instance_method"></a>
- **`@return`** [Hash] Keyword arguments for {#search_method}

### `search_method()` <a id="method-i-search_method"></a> <a id="search_method-instance_method"></a>
- **`@return`** [Symbol] LongTermMemory method that runs this query

### `search_scope()` <a id="method-i-search_scope"></a> <a id="search_scope-instance_method"></a>
Normalized timeframe and the text to search for. With timeframe: :auto the
timeframe is extracted from the topic and removed from the query.
- **`@return`** [Array(Object, String)] [timeframe, query]

### `semantic?()` <a id="method-i-semantic-3F"></a> <a id="semantic?-instance_method"></a>
- **`@return`** [Boolean] true for strategies that need a query embedding

### `validate!()` <a id="method-i-validate-21"></a> <a id="validate!-instance_method"></a>
- **`@raise`** [ValidationError] for an invalid option value

### `with_history(nodes)` <a id="method-i-with_history"></a> <a id="with_history-instance_method"></a>
- **`@param`** `nodes` [Array<Hash>] Nodes found by {#search}
- **`@return`** [Array<Hash>] the nodes, each followed by the states it
replaced when include_history is set (see HTM::Timeline.with_history)
