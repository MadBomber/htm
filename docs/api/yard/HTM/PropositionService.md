# Class HTM::PropositionService <a id="class-HTM-PropositionService"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | [HTM::CircuitBreaker::Guarded](CircuitBreaker/Guarded.md) |
| **Defined in** | lib/htm/proposition_service.rb |

Proposition Service - Extracts atomic factual propositions from text

This service breaks complex text into simple, self-contained factual
statements that can be stored as independent memory nodes. Each proposition:
*   Expresses a single fact
*   Is understandable without context
*   Uses full names, not pronouns
*   Includes relevant dates/qualifiers
*   Contains one subject-predicate relationship

The actual LLM call is delegated to HTM.configuration.proposition_extractor.
An extractor that takes a second argument is also given the context of the
text (see HTM::PropositionContext): what precedes it, the date it is from, who
said it and the propositions already stored.

A proposition that begins with a "[speaker: NAME]" marker was said by NAME in
a conversation; .extract_attributed returns the speaker beside the text,
.extract returns the text alone.

**`@example`**
```ruby
propositions = HTM::PropositionService.extract(
  "In 1969, Neil Armstrong became the first person to walk on the Moon during Apollo 11."
)
# => ["Neil Armstrong was an astronaut.",
#     "Neil Armstrong walked on the Moon in 1969.",
#     "Neil Armstrong was the first person to walk on the Moon.",
#     "Neil Armstrong walked on the Moon during the Apollo 11 mission.",
#     "The Apollo 11 mission occurred in 1969."]
```

## Constants
### `META_RESPONSE_PATTERNS` <a id="constant-META_RESPONSE_PATTERNS"></a> <a id="META_RESPONSE_PATTERNS-constant"></a>
Patterns that indicate meta-responses (LLM asking for input instead of
extracting)

### `NO_SPEAKER` <a id="constant-NO_SPEAKER"></a> <a id="NO_SPEAKER-constant"></a>
Speaker names that mean nobody was named

### `REJECTION_LOGS` <a id="constant-REJECTION_LOGS"></a> <a id="REJECTION_LOGS-constant"></a>
How each logged rejection is reported: [log level, message builder]

### `SPEAKER_MARKER` <a id="constant-SPEAKER_MARKER"></a> <a id="SPEAKER_MARKER-constant"></a>
The marker an extractor puts before a proposition taken from a conversation:
"[speaker: user] The user said ..."

## Public Class Methods
### `attribute(line, default_speaker: nil)` <a id="method-c-attribute"></a> <a id="attribute-class_method"></a>
Split a proposition line into its text and its speaker
- **`@param`** `line` [String] a proposition, with or without a speaker marker
- **`@param`** `default_speaker` [String, nil] the speaker of a line without a marker
- **`@return`** [Proposition]

### `attribute_all(lines, default_speaker: nil)` <a id="method-c-attribute_all"></a> <a id="attribute_all-class_method"></a>
Attribute each parsed line, then keep the valid, distinct propositions
- **`@param`** `lines` [Array<String>] parsed proposition lines
- **`@param`** `default_speaker` [String, nil] the speaker of lines without a marker
- **`@return`** [Array<Proposition>] the first proposition of each distinct text

### `call_extractor(extractor, content, context)` <a id="method-c-call_extractor"></a> <a id="call_extractor-class_method"></a>
Call `extractor` with the content, and with the context when it takes one
- **`@param`** `extractor` [#call] takes (content) or (content, context)
- **`@param`** `content` [String]
- **`@param`** `context` [Hash]
- **`@return`** [String, Array] the extractor's reply

### `circuit_breaker()` <a id="method-c-circuit_breaker"></a> <a id="circuit_breaker-class_method"></a>
- **`@return`** [HTM::CircuitBreaker] this service's circuit breaker

### `circuit_breaker_name()` <a id="method-c-circuit_breaker_name"></a> <a id="circuit_breaker_name-class_method"></a>
- **`@return`** [String] snake_case name of the extending class

### `context_speaker(context)` <a id="method-c-context_speaker"></a> <a id="context_speaker-class_method"></a>
The speaker a context names
- **`@param`** `context` [Hash, nil] speaker: under a Symbol or String key
- **`@return`** [String, nil]

### `extract(content, context: {})` <a id="method-c-extract"></a> <a id="extract-class_method"></a>
Extract propositions from text content
- **`@param`** `content` [String] Text to analyze
- **`@param`** `context` [Hash] What is known about the text (see .extract_attributed)
- **`@raise`** [CircuitBreakerOpenError] If circuit breaker is open
- **`@raise`** [PropositionError] If extraction fails
- **`@return`** [Array<String>] Array of atomic propositions

### `extract_attributed(content, context: {})` <a id="method-c-extract_attributed"></a> <a id="extract_attributed-class_method"></a>
Extract propositions from text content, each with its speaker
- **`@param`** `content` [String] Text to analyze
- **`@param`** `context` [Hash] What is known about the text, all optional:
preceding_context: [String] the text just before it, observed_on:
[Time, Date, String] the date it is from, speaker: [String] who said
it, existing: [Array<String>] propositions already stored
- **`@raise`** [CircuitBreakerOpenError] If circuit breaker is open
- **`@raise`** [PropositionError] If extraction fails
- **`@return`** [Array<Proposition>] valid propositions, one per distinct text;
a proposition with no marker of its own takes the context's speaker

### `failing_as(error, failure)` <a id="method-c-failing_as"></a> <a id="failing_as-class_method"></a>
Run the block, reporting whatever goes wrong in it as the service's own error:
an open circuit and `error` itself pass through, anything else is logged under
the service's name and raised as `error`
- **`@param`** `error` [Class] the service's error class, e.g. HTM::EntityError
- **`@param`** `failure` [String] what failed, e.g. "Entity extraction failed"
- **`@raise`** [HTM::CircuitBreakerOpenError, error]
- **`@return`** [Object] the block's value

### `keep_proposition?(proposition)` <a id="method-c-keep_proposition-3F"></a> <a id="keep_proposition?-class_method"></a>
Decide whether to keep a proposition, logging why it is dropped
- **`@param`** `proposition` [String] Proposition to check
- **`@return`** [Boolean] True if the proposition is valid

### `max_length()` <a id="method-c-max_length"></a> <a id="max_length-class_method"></a>
Get maximum character length from config
- **`@return`** [Integer] Maximum character count for valid propositions

### `meta_response?(proposition)` <a id="method-c-meta_response-3F"></a> <a id="meta_response?-class_method"></a>
Check if proposition is a meta-response (LLM asking for input)
- **`@param`** `proposition` [String] Proposition to check
- **`@return`** [Boolean] True if it's a meta-response

### `min_length()` <a id="method-c-min_length"></a> <a id="min_length-class_method"></a>
Get minimum character length from config
- **`@return`** [Integer] Minimum character count for valid propositions

### `min_words()` <a id="method-c-min_words"></a> <a id="min_words-class_method"></a>
Get minimum words from config
- **`@return`** [Integer] Minimum word count for valid propositions

### `normalize_speaker(name)` <a id="method-c-normalize_speaker"></a> <a id="normalize_speaker-class_method"></a>
A speaker's name as it is stored: trimmed and lowercase, so that "User" and
"user" filter alike
- **`@param`** `name` [String, Symbol, nil]
- **`@return`** [String, nil] nil when no speaker is named

### `parse_propositions(raw_propositions)` <a id="method-c-parse_propositions"></a> <a id="parse_propositions-class_method"></a>
Parse proposition response (handles string or array input)
- **`@param`** `raw_propositions` [String, Array] Raw response from extractor
- **`@return`** [Array<String>] Parsed proposition strings

### `rejection_reason(proposition)` <a id="method-c-rejection_reason"></a> <a id="rejection_reason-class_method"></a>
Why a proposition is not valid
- **`@param`** `proposition` [String] Proposition to check
- **`@return`** [Symbol, nil] :too_short, :too_long, :no_words, :few_words,
:meta_response, or nil when the proposition is valid

### `reset_circuit_breaker!()` <a id="method-c-reset_circuit_breaker-21"></a> <a id="reset_circuit_breaker!-class_method"></a>
Reset the circuit breaker (useful for testing)
- **`@return`** [void]

### `takes_context?(extractor)` <a id="method-c-takes_context-3F"></a> <a id="takes_context?-class_method"></a>
True when `extractor` accepts a second positional argument. A custom extractor
written as ->(text) { ... } does not, and is not given one.
- **`@param`** `extractor` [Proc, Method, #call]
- **`@return`** [Boolean]

### `valid_proposition?(proposition)` <a id="method-c-valid_proposition-3F"></a> <a id="valid_proposition?-class_method"></a>
Validate single proposition
- **`@param`** `proposition` [String] Proposition to validate
- **`@return`** [Boolean] True if valid

### `validate_and_filter_propositions(propositions)` <a id="method-c-validate_and_filter_propositions"></a> <a id="validate_and_filter_propositions-class_method"></a>
Validate and filter propositions
- **`@param`** `propositions` [Array<String>] Parsed propositions
- **`@return`** [Array<String>] Valid propositions only
