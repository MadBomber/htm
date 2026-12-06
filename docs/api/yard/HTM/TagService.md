# Class HTM::TagService <a id="class-HTM-TagService"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | [HTM::CircuitBreaker::Guarded](CircuitBreaker/Guarded.md) |
| **Defined in** | lib/htm/tag_service.rb |

Tag Service - Processes and validates hierarchical tags

This service wraps the configured tag extractor and provides:
*   Response parsing (string or array)
*   Format validation (lowercase, alphanumeric, hyphens, colons)
*   Depth validation (max 5 levels)
*   Ontology consistency
*   Circuit breaker protection for external LLM failures

The actual LLM call is delegated to HTM.configuration.tag_extractor

## Constants
### `NEVER_PLURAL_SUFFIXES` <a id="constant-NEVER_PLURAL_SUFFIXES"></a> <a id="NEVER_PLURAL_SUFFIXES-constant"></a>
Endings no English plural has, so a level ending in one is a name (alchemycms,
nextjs, saas), never a plural to trim

### `SINGULARIZE_SKIP_LIST` <a id="constant-SINGULARIZE_SKIP_LIST"></a> <a id="SINGULARIZE_SKIP_LIST-constant"></a>
Words that should NOT be singularized (proper nouns, technical terms, etc.)

### `SINGULAR_SUFFIXES` <a id="constant-SINGULAR_SUFFIXES"></a> <a id="SINGULAR_SUFFIXES-constant"></a>
Endings of words that are usually singular already: -ics (analytics,
robotics), -ous (adjectives: victorious, precious), -ss (class, access), -sis
(diagnosis, necropsis, dyserythropoiesis)

### `TAG_FORMAT` <a id="constant-TAG_FORMAT"></a> <a id="TAG_FORMAT-constant"></a>
Validation regex

## Public Class Methods
### `accepted_tag(tag)` <a id="method-c-accepted_tag"></a> <a id="accepted_tag-class_method"></a>
Return a tag if it is valid; otherwise log why and return nil
- **`@param`** `tag` [String] Normalized tag
- **`@return`** [String, nil]

### `circuit_breaker()` <a id="method-c-circuit_breaker"></a> <a id="circuit_breaker-class_method"></a>
- **`@return`** [HTM::CircuitBreaker] this service's circuit breaker

### `circuit_breaker_name()` <a id="method-c-circuit_breaker_name"></a> <a id="circuit_breaker_name-class_method"></a>
- **`@return`** [String] snake_case name of the extending class

### `extract(content, existing_ontology: [])` <a id="method-c-extract"></a> <a id="extract-class_method"></a>
Extract tags with validation and processing
- **`@param`** `content` [String] Text to analyze
- **`@param`** `existing_ontology` [Array<String>] Sample of existing tags for context
- **`@raise`** [CircuitBreakerOpenError] If circuit breaker is open
- **`@return`** [Array<String>] Validated tag names

### `failing_as(error, failure)` <a id="method-c-failing_as"></a> <a id="failing_as-class_method"></a>
Run the block, reporting whatever goes wrong in it as the service's own error:
an open circuit and `error` itself pass through, anything else is logged under
the service's name and raised as `error`
- **`@param`** `error` [Class] the service's error class, e.g. HTM::EntityError
- **`@param`** `failure` [String] what failed, e.g. "Entity extraction failed"
- **`@raise`** [HTM::CircuitBreakerOpenError, error]
- **`@return`** [Object] the block's value

### `hierarchy_problem(levels)` <a id="method-c-hierarchy_problem"></a> <a id="hierarchy_problem-class_method"></a>
Ontological validation of a tag's levels
- **`@param`** `levels` [Array<String>] The tag split on ':'
- **`@return`** [String, nil] The problem, or nil when the hierarchy is sound

### `max_depth()` <a id="method-c-max_depth"></a> <a id="max_depth-class_method"></a>
Maximum tag hierarchy depth (configurable, default 4)
- **`@return`** [Integer] Max depth (3 colons max by default)

### `parse_hierarchy(tag)` <a id="method-c-parse_hierarchy"></a> <a id="parse_hierarchy-class_method"></a>
Parse hierarchical structure of a tag
- **`@param`** `tag` [String] Hierarchical tag (e.g., "ai:llm:embedding")
- **`@return`** [Hash] Hierarchy structure
{
  full: "ai:llm:embedding",
  root: "ai",
  parent: "ai:llm",
  levels: ["ai", "llm", "embedding"],
  depth: 3
}

### `parse_tags(raw_tags)` <a id="method-c-parse_tags"></a> <a id="parse_tags-class_method"></a>
Parse tag response (handles string or array input)
- **`@param`** `raw_tags` [String, Array] Raw response from extractor
- **`@return`** [Array<String>] Parsed tag strings

### `plural_candidate?(level, keep: [])` <a id="method-c-plural_candidate-3F"></a> <a id="plural_candidate?-class_method"></a>
Does a tag level look like a regular plural worth singularizing?
- **`@param`** `level` [String] Single tag level
- **`@param`** `keep` [Array<String>] names to leave plural (see proper_plurals)
- **`@return`** [Boolean]

### `proper_plurals(content)` <a id="method-c-proper_plurals"></a> <a id="proper_plurals-class_method"></a>
Words in `content` that end in "s" and are spelled as names: an inner capital
(AlchemyCMS, ActiveAgents, DNS) or an underscore (active_jobs). Returned
lowercased without "_" or "-", the way a tag level is compared with them.
- **`@param`** `content` [String, nil]
- **`@return`** [Array<String>]

### `reset_circuit_breaker!()` <a id="method-c-reset_circuit_breaker-21"></a> <a id="reset_circuit_breaker!-class_method"></a>
Reset the circuit breaker (useful for testing)
- **`@return`** [void]

### `singularize_level(level, keep: [])` <a id="method-c-singularize_level"></a> <a id="singularize_level-class_method"></a>
Singularize a single tag level with safety checks
- **`@param`** `level` [String] Single tag level
- **`@param`** `keep` [Array<String>] names to leave plural (see proper_plurals)
- **`@return`** [String] Singularized level or original if skipped

### `singularize_tag_levels(tag, keep: [])` <a id="method-c-singularize_tag_levels"></a> <a id="singularize_tag_levels-class_method"></a>
Normalize tag levels to singular form

Converts plural levels to singular using ActiveSupport's singularize. This
ensures taxonomy consistency (e.g., "users" -> "user").

Skips:
*   Proper nouns and technical terms (Rails, MkDocs, etc.)
*   Words ending in -ics (analytics, robotics, etc.)
*   Words ending in -sis (diagnosis, necropsis, etc.)
*   Words that don't end in common plural patterns
- **`@param`** `tag` [String] Tag with potentially plural levels
- **`@param`** `keep` [Array<String>] names to leave plural (see proper_plurals)
- **`@return`** [String] Tag with all levels singularized

### `tag_problem(tag)` <a id="method-c-tag_problem"></a> <a id="tag_problem-class_method"></a>
Describe what is wrong with a tag
- **`@param`** `tag` [String] Tag to check
- **`@return`** [String, nil] The problem, or nil when the tag is valid

### `valid_tag?(tag)` <a id="method-c-valid_tag-3F"></a> <a id="valid_tag?-class_method"></a>
Validate single tag format
- **`@param`** `tag` [String] Tag to validate
- **`@return`** [Boolean] True if valid

### `validate_and_filter_tags(tags, content: nil)` <a id="method-c-validate_and_filter_tags"></a> <a id="validate_and_filter_tags-class_method"></a>
Validate and filter tags
- **`@param`** `tags` [Array<String>] Parsed tags
- **`@param`** `content` [String, nil] The text the tags came from; names it
spells like AlchemyCMS stay plural (see proper_plurals)
- **`@return`** [Array<String>] Valid tags only
