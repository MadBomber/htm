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

### `metadata!(metadata)` <a id="method-c-metadata-21"></a> <a id="metadata!-class_method"></a>
- **`@param`** `metadata` [Object] Metadata that must be a Hash with String or Symbol keys
- **`@raise`** [ValidationError] if metadata is not a Hash or has another key type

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

### `tag!(tag)` <a id="method-c-tag-21"></a> <a id="tag!-class_method"></a>
- **`@param`** `tag` [Object] A single manual tag
- **`@raise`** [ValidationError] unless tag is a String in {TAG_FORMAT}

### `tags!(tags)` <a id="method-c-tags-21"></a> <a id="tags!-class_method"></a>
- **`@param`** `tags` [Array<String>] Manual tags passed to HTM#remember
- **`@raise`** [ValidationError] if tags is not an Array or holds a malformed tag

### `timeframe!(timeframe)` <a id="method-c-timeframe-21"></a> <a id="timeframe!-class_method"></a>
- **`@param`** `timeframe` [Object] Timeframe passed to HTM#recall
- **`@raise`** [ValidationError] unless HTM::Timeframe accepts it
