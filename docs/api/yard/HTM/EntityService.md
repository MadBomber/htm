# Class HTM::EntityService <a id="class-HTM-EntityService"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | [HTM::CircuitBreaker::Guarded](CircuitBreaker/Guarded.md) |
| **Defined in** | lib/htm/entity_service.rb |

Entity Service - finds the named entities in a text

This service wraps the configured entity extractor and provides:
*   Response parsing (JSON text, with or without a code fence, an Array of
    Hashes, or a Hash with an "entities" list)
*   Validation (configured types only, usable names, min_confidence; no
    pronouns or bare generic references such as "she" or "the company"; no
    mention whose surface text the content does not have)
*   Name normalization (Unicode NFC, whitespace; see HTM::EntityText)
*   Character offsets, found here by locating each surface text in the content
    (the extractor is never asked for them)
*   Circuit breaker protection for external LLM failures

The actual LLM call is delegated to HTM.configuration.entity_extractor, called
with the text and the known entity names by type. Each mention it returns
needs "text" (the entity as written), "type" and "canonical_name";
"confidence" is optional.

**`@example`**
```ruby
HTM::EntityService.extract("Dr. Chen joined Acme Corp in Berlin.")
# => [{ text: "Dr. Chen", type: "person", canonical_name: "Alice Chen",
#       confidence: 0.9, start_offset: 0, end_offset: 8 }, ...]
```

## Constants
### `NAME_KEYS` <a id="constant-NAME_KEYS"></a> <a id="NAME_KEYS-constant"></a>
Keys an extractor may use for a mention's canonical name, then its surface
text

### `TEXT_KEYS` <a id="constant-TEXT_KEYS"></a> <a id="TEXT_KEYS-constant"></a>
Not documented.

## Public Class Methods
### `accepted(mention)` <a id="method-c-accepted"></a> <a id="accepted-class_method"></a>
Return a mention if it is valid; otherwise log why and return nil
- **`@param`** `mention` [Hash] a normalized mention
- **`@return`** [Hash, nil]

### `circuit_breaker()` <a id="method-c-circuit_breaker"></a> <a id="circuit_breaker-class_method"></a>
- **`@return`** [HTM::CircuitBreaker] this service's circuit breaker

### `circuit_breaker_name()` <a id="method-c-circuit_breaker_name"></a> <a id="circuit_breaker_name-class_method"></a>
- **`@return`** [String] snake_case name of the extending class

### `confidence_of(value)` <a id="method-c-confidence_of"></a> <a id="confidence_of-class_method"></a>
A confidence as a Float between 0 and 1
- **`@param`** `value` [Object] a number, numeric text, or anything else
- **`@return`** [Float, nil] nil when it is not a number

### `extract(content, existing_entities: {})` <a id="method-c-extract"></a> <a id="extract-class_method"></a>
Extract entity mentions with validation and processing
- **`@param`** `content` [String] Text to analyze
- **`@param`** `existing_entities` [Hash{String => Array<String>}] known entity
names by type, for the extractor to reuse
- **`@raise`** [CircuitBreakerOpenError] If circuit breaker is open
- **`@raise`** [EntityError] If extraction fails
- **`@return`** [Array<Hash>] mentions: { text:, type:, canonical_name:,
confidence:, start_offset:, end_offset: } (confidence may be nil)

### `failing_as(error, failure)` <a id="method-c-failing_as"></a> <a id="failing_as-class_method"></a>
Run the block, reporting whatever goes wrong in it as the service's own error:
an open circuit and `error` itself pass through, anything else is logged under
the service's name and raised as `error`
- **`@param`** `error` [Class] the service's error class, e.g. HTM::EntityError
- **`@param`** `failure` [String] what failed, e.g. "Entity extraction failed"
- **`@raise`** [HTM::CircuitBreakerOpenError, error]
- **`@return`** [Object] the block's value

### `first_present(mention, keys)` <a id="method-c-first_present"></a> <a id="first_present-class_method"></a>
The first value among `keys` that is not blank
- **`@param`** `mention` [Hash] String-keyed
- **`@param`** `keys` [Array<String>]
- **`@return`** [String] '' when every one is blank

### `known_type?(type)` <a id="method-c-known_type-3F"></a> <a id="known_type?-class_method"></a>
Is this type one of the configured entity types?
- **`@param`** `type` [String, Symbol]
- **`@return`** [Boolean]

### `length_problem(name, max_length: HTM.config.entity_max_name_length)` <a id="method-c-length_problem"></a> <a id="length_problem-class_method"></a>
Describe a name or surface text too long to store
- **`@param`** `name` [String]
- **`@param`** `max_length` [Integer]
- **`@return`** [String, nil] The problem, or nil when it fits

### `located(mention, content)` <a id="method-c-located"></a> <a id="located-class_method"></a>
A mention with the offsets of its surface text in the content
(HTM::EntityText.locate: whole words, whatever the case, the spacing and the
Unicode normalization form)
- **`@param`** `mention` [Hash] a normalized mention
- **`@param`** `content` [String, nil]
- **`@return`** [Hash, nil] nil, logging it, when a given content does not have the text

### `mention_list(reply)` <a id="method-c-mention_list"></a> <a id="mention_list-class_method"></a>
The mentions in a reply that is a JSON object: its "entities" list, or the
object itself when it is one mention given alone
- **`@param`** `reply` [Hash] String-keyed
- **`@return`** [Array] [] for an object that is neither

### `mention_problem(mention, config = HTM.config)` <a id="method-c-mention_problem"></a> <a id="mention_problem-class_method"></a>
Describe what is wrong with a normalized mention
- **`@param`** `mention` [Hash]
- **`@param`** `config` [HTM::Config] gives the allowed types and min_confidence
- **`@return`** [String, nil] The problem, or nil when the mention is valid

### `name_problem(name, max_length: HTM.config.entity_max_name_length)` <a id="method-c-name_problem"></a> <a id="name_problem-class_method"></a>
Describe what is wrong with an entity name
- **`@param`** `name` [String] a normalized name
- **`@param`** `max_length` [Integer]
- **`@return`** [String, nil] The problem, or nil when the name is usable

### `names_problem(name, text)` <a id="method-c-names_problem"></a> <a id="names_problem-class_method"></a>
Describe what is wrong with a mention's canonical name or surface text
- **`@param`** `name` [String] the normalized canonical name
- **`@param`** `text` [String] the normalized surface text
- **`@return`** [String, nil] The first problem, or nil when both are usable names

### `normalize(mention)` <a id="method-c-normalize"></a> <a id="normalize-class_method"></a>
A raw mention with its names and type normalized
- **`@param`** `mention` [Hash] String-keyed
- **`@return`** [Hash] { text:, type:, canonical_name:, confidence: }

### `parse_entities(raw)` <a id="method-c-parse_entities"></a> <a id="parse_entities-class_method"></a>
Parse an extractor response into raw mention Hashes
- **`@param`** `raw` [String, Array, Hash, nil] JSON text, a list of mentions,
or a Hash holding the list under "entities"
- **`@raise`** [EntityError] for any other response, or text that is not JSON
- **`@return`** [Array<Hash>] String-keyed; items that are not Hashes are dropped

### `reference_problem(*names)` <a id="method-c-reference_problem"></a> <a id="reference_problem-class_method"></a>
Describe a mention that names nothing: its canonical name or its surface text
is a pronoun or a bare generic reference ("she", "the company"). Stored, such
a text would become an alias that almost any query matches. Only extracted
mentions are checked: an entity linked by hand (HTM::EntityResolver) may have
any name.
- **`@param`** `names` [Array<String>] the mention's normalized names
- **`@return`** [String, nil] The problem, or nil when every one is a name

### `reset_circuit_breaker!()` <a id="method-c-reset_circuit_breaker-21"></a> <a id="reset_circuit_breaker!-class_method"></a>
Reset the circuit breaker (useful for testing)
- **`@return`** [void]

### `validate_and_filter(mentions, content: nil)` <a id="method-c-validate_and_filter"></a> <a id="validate_and_filter-class_method"></a>
Normalize the parsed mentions, drop the invalid ones (logging why), remove
repeats and locate each in the content. A mention whose surface text the
content does not have was made up by the extractor and is dropped.
- **`@param`** `mentions` [Array<Hash>] String-keyed raw mentions
- **`@param`** `content` [String, nil] the text they came from; without it
nothing is located and every valid mention is kept
- **`@return`** [Array<Hash>] see .extract
