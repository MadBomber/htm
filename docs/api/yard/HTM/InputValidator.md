# Module HTM::InputValidator <a id="module-HTM-InputValidator"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/input_validator.rb |

Validates arguments to HTM's public API. Every check raises
HTM::ValidationError with a message naming the offending argument.

## Constants
### `TAG_FORMAT` <a id="constant-TAG_FORMAT"></a> <a id="TAG_FORMAT-constant"></a>
Hierarchical tag format: lowercase alphanumeric/hyphen segments joined by
colons

## Public Class Methods
### `array!(array, name, max_size: MAX_ARRAY_SIZE)` <a id="method-c-array-21"></a> <a id="array!-class_method"></a>
- **`@param`** `array` [Object] Value that must be an Array
- **`@param`** `name` [String] Argument name for the error message
- **`@param`** `max_size` [Integer] Largest allowed size
- **`@raise`** [ValidationError] if array is not an Array or is too large

### `boolean!(value, name)` <a id="method-c-boolean-21"></a> <a id="boolean!-class_method"></a>
- **`@param`** `value` [Object] Value that must be true or false
- **`@param`** `name` [String] Argument name for the error message
- **`@raise`** [ValidationError] unless value is true or false
- **`@return`** [Boolean] the value

### `event_times!(**times)` <a id="method-c-event_times-21"></a> <a id="event_times!-class_method"></a>
The event-time arguments of HTM#remember, as Times
- **`@param`** `times` [Hash] occurred_at:, occurred_until:, valid_from:, valid_until:
- **`@raise`** [ValidationError] for a value that is not a time, or a span that ends before it starts
- **`@return`** [Hash] the same keys with Time (or nil) values

### `known_nodes!(ids, scope, message)` <a id="method-c-known_nodes-21"></a> <a id="known_nodes!-class_method"></a>
- **`@param`** `ids` [Array<Integer>] node ids
- **`@param`** `scope` [Sequel::Dataset] the nodes they must be among
- **`@param`** `message` [String] error message, followed by the missing ids
- **`@raise`** [ValidationError] when any id has no node in +scope+
- **`@return`** [Array<Integer>] the ids

### `metadata!(metadata)` <a id="method-c-metadata-21"></a> <a id="metadata!-class_method"></a>
- **`@param`** `metadata` [Object] Metadata that must be a Hash with String or Symbol keys
- **`@raise`** [ValidationError] if metadata is not a Hash or has another key type

### `node_ids!(value, name)` <a id="method-c-node_ids-21"></a> <a id="node_ids!-class_method"></a>
- **`@param`** `value` [nil, Integer, String, Array] node id(s) HTM#remember(supersedes:) retires
- **`@raise`** [ValidationError] unless every id is a positive integer
- **`@return`** [Array<Integer>] the ids, de-duplicated

### `positive_integer!(value, name)` <a id="method-c-positive_integer-21"></a> <a id="positive_integer!-class_method"></a>
- **`@param`** `value` [Object] Value that must be a positive Integer
- **`@param`** `name` [String] Argument name for the error message
- **`@raise`** [ValidationError] unless value is a positive Integer

### `recall_strategy!(strategy)` <a id="method-c-recall_strategy-21"></a> <a id="recall_strategy!-class_method"></a>
- **`@param`** `strategy` [Object] Search strategy passed to HTM#recall
- **`@raise`** [ValidationError] unless strategy is one of {HTM::VALID_RECALL_STRATEGIES}

### `remember_content!(content)` <a id="method-c-remember_content-21"></a> <a id="remember_content!-class_method"></a>
Validates content passed to HTM#remember and returns it stripped
- **`@param`** `content` [Object] Raw content
- **`@raise`** [ValidationError] if content is nil, blank or too large
- **`@return`** [String] Stripped content

### `span!(times, start, stop)` <a id="method-c-span-21"></a> <a id="span!-class_method"></a>
- **`@raise`** [ValidationError] when times[stop] is before times[start]

### `tag!(tag)` <a id="method-c-tag-21"></a> <a id="tag!-class_method"></a>
- **`@param`** `tag` [Object] A single manual tag
- **`@raise`** [ValidationError] unless tag is a String in {TAG_FORMAT}

### `tags!(tags)` <a id="method-c-tags-21"></a> <a id="tags!-class_method"></a>
- **`@param`** `tags` [Array<String>] Manual tags passed to HTM#remember
- **`@raise`** [ValidationError] if tags is not an Array or holds a malformed tag

### `time!(value, name)` <a id="method-c-time-21"></a> <a id="time!-class_method"></a>
- **`@param`** `value` [nil, Time, Date, DateTime, String] a moment; Strings may
be ISO8601 or natural language ("yesterday", "March 3, 2025")
- **`@param`** `name` [String] argument name for the error message
- **`@raise`** [ValidationError] when the value is not a time
- **`@return`** [Time, nil]

### `time_axis!(axis)` <a id="method-c-time_axis-21"></a> <a id="time_axis!-class_method"></a>
- **`@param`** `axis` [Object] :event, :recorded (or their String forms), or nil
- **`@raise`** [ValidationError] for any other axis
- **`@return`** [Symbol] the axis

### `timeframe!(timeframe)` <a id="method-c-timeframe-21"></a> <a id="timeframe!-class_method"></a>
- **`@param`** `timeframe` [Object] Timeframe passed to HTM#recall
- **`@raise`** [ValidationError] unless HTM::Timeframe accepts it

### `transition!(value)` <a id="method-c-transition-21"></a> <a id="transition!-class_method"></a>
- **`@param`** `value` [nil, String, Symbol] kind of change: removed, restored or changed
- **`@raise`** [ValidationError] for anything else
- **`@return`** [String, nil]
