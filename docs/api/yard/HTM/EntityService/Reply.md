# Module HTM::EntityService::Reply <a id="module-HTM-EntityService-Reply"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/entity_service.rb |

Finds the JSON in an extractor's text reply

## Constants
### `BRACKET_DEPTH` <a id="constant-BRACKET_DEPTH"></a> <a id="BRACKET_DEPTH-constant"></a>
How each bracket changes the nesting depth

### `CODE_FENCE` <a id="constant-CODE_FENCE"></a> <a id="CODE_FENCE-constant"></a>
A ``` fence around a reply, with its optional language tag

### `JSON_TOKEN` <a id="constant-JSON_TOKEN"></a> <a id="JSON_TOKEN-constant"></a>
What .bracketed reads a reply as: JSON strings and brackets

### `MAX_CANDIDATES` <a id="constant-MAX_CANDIDATES"></a> <a id="MAX_CANDIDATES-constant"></a>
Opening brackets of a reply .candidates tries

## Public Class Methods
### `bracketed(text)` <a id="method-c-bracketed"></a> <a id="bracketed-class_method"></a>
The start of a text up to the bracket that closes its first one, brackets
inside JSON strings not counted
- **`@param`** `text` [String] starting with "[" or "{"
- **`@return`** [String, nil] nil when the bracket is never closed

### `candidates(body)` <a id="method-c-candidates"></a> <a id="candidates-class_method"></a>
The parts of a reply that may be its JSON: from each "[" or "{" (the first
MAX_CANDIDATES of them) to the bracket closing it; the whole reply when no
bracket is closed
- **`@param`** `body` [String]
- **`@return`** [Array<String>] in the order they start

### `holds_mentions?(parsed)` <a id="method-c-holds_mentions-3F"></a> <a id="holds_mentions?-class_method"></a>
- **`@param`** `parsed` [Array, Hash]
- **`@return`** [Boolean] whether it is an object, or a list with an object in it

### `json(text)` <a id="method-c-json"></a> <a id="json-class_method"></a>
- **`@param`** `text` [String]
- **`@return`** [Array, Hash, nil] the text parsed as JSON; nil when it is
not JSON, or not a list or an object

### `parse(text)` <a id="method-c-parse"></a> <a id="parse-class_method"></a>
Parse the JSON in an LLM reply: bare, inside a code fence, or surrounded by
prose (which may itself hold brackets). Of the bracketed parts that are JSON,
the first that can hold mentions wins over one that cannot ("[1]").
- **`@param`** `text` [String]
- **`@raise`** [EntityError] when the reply holds no JSON
- **`@return`** [Array, Hash] [] for a blank reply
