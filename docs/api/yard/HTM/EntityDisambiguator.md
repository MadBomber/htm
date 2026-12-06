# Class HTM::EntityDisambiguator <a id="class-HTM-EntityDisambiguator"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | [HTM::CircuitBreaker::Guarded](CircuitBreaker/Guarded.md) |
| **Defined in** | lib/htm/entity_disambiguator.rb |

Entity Disambiguator - picks, among several known entities with similar names,
the one a mention in a text refers to.

Only entity.resolution auto asks it, and only when pg_trgm found more than one
candidate (HTM::EntityResolver#fuzzy_match). The decision is delegated to
HTM.configuration.entity_disambiguator, called with

    mention    - { name:, type:, surface_text: }
    context    - the text the mention was found in (may be empty)
    candidates - [{ id:, name:, type:, aliases:, description: }, ...]

It answers with a candidate's id (an Integer, or text holding just the id), a
candidate's name, a candidate Hash, or nil / anything else for "none of them,
or not sure". The call goes through a circuit breaker (entity_disambiguator).
Whatever goes wrong counts as "not sure": the caller then creates a new
entity, and duplicates are left to the entity_curator team, so an ambiguous
name is never merged silently.

**`@example`**
```ruby
HTM::EntityDisambiguator.choose(mention: { name: 'A. Chen', type: 'person', surface_text: 'A. Chen' },
                                context: node.content, candidates: [alice, adam])
# => alice, or nil
```

## Constants
### `ID_REPLY` <a id="constant-ID_REPLY"></a> <a id="ID_REPLY-constant"></a>
A reply that is just a candidate id: "42", "id 42", "[42]."

## Public Class Methods
### `choose(mention:, candidates:, context: nil)` <a id="method-c-choose"></a> <a id="choose-class_method"></a>
The candidate the mention refers to, as the configured disambiguator sees it
- **`@param`** `mention` [Hash] name:, type:, surface_text: of the mention
- **`@param`** `candidates` [Array<HTM::Models::Entity>] the entities it may be
- **`@param`** `context` [String, nil] the text the mention was found in
- **`@return`** [HTM::Models::Entity, nil] one of the candidates; nil when the
disambiguator names none of them, is unsure, fails, or its circuit is open

### `circuit_breaker()` <a id="method-c-circuit_breaker"></a> <a id="circuit_breaker-class_method"></a>
- **`@return`** [HTM::CircuitBreaker] this service's circuit breaker

### `circuit_breaker_name()` <a id="method-c-circuit_breaker_name"></a> <a id="circuit_breaker_name-class_method"></a>
- **`@return`** [String] snake_case name of the extending class

### `describe(entity)` <a id="method-c-describe"></a> <a id="describe-class_method"></a>
A candidate as the disambiguator is shown it
- **`@param`** `entity` [HTM::Models::Entity]
- **`@return`** [Hash] id:, name:, type:, aliases:, description:

### `failing_as(error, failure)` <a id="method-c-failing_as"></a> <a id="failing_as-class_method"></a>
Run the block, reporting whatever goes wrong in it as the service's own error:
an open circuit and `error` itself pass through, anything else is logged under
the service's name and raised as `error`
- **`@param`** `error` [Class] the service's error class, e.g. HTM::EntityError
- **`@param`** `failure` [String] what failed, e.g. "Entity extraction failed"
- **`@raise`** [HTM::CircuitBreakerOpenError, error]
- **`@return`** [Object] the block's value

### `pick(answer, candidates)` <a id="method-c-pick"></a> <a id="pick-class_method"></a>
The candidate an answer names
- **`@param`** `answer` [Integer, String, Hash, nil] what the disambiguator returned (a Hash names a candidate by id: or name:)
- **`@param`** `candidates` [Array<HTM::Models::Entity>]
- **`@return`** [HTM::Models::Entity, nil] nil unless the answer names exactly one of the candidates

### `pick_text(text, candidates)` <a id="method-c-pick_text"></a> <a id="pick_text-class_method"></a>
The candidate a text answer names: by its name, else by an id that is all the
text holds
- **`@param`** `text` [String]
- **`@param`** `candidates` [Array<HTM::Models::Entity>]
- **`@return`** [HTM::Models::Entity, nil]

### `reset_circuit_breaker!()` <a id="method-c-reset_circuit_breaker-21"></a> <a id="reset_circuit_breaker!-class_method"></a>
Reset the circuit breaker (useful for testing)
- **`@return`** [void]
