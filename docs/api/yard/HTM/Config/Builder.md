# Module HTM::Config::Builder <a id="module-HTM-Config-Builder"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/config/builder.rb |

Builds HTM's default logger, token counter and RubyLLM-backed callables
(embedding generator, tag extractor, proposition extractor), and parses the
LLM responses they get back

## Constants
### `EMBEDDING_READERS` <a id="constant-EMBEDDING_READERS"></a> <a id="EMBEDDING_READERS-constant"></a>
Messages that yield an embedding from a response object, tried in order, each
with how to finish the value it returns

### `TEXT_READERS` <a id="constant-TEXT_READERS"></a> <a id="TEXT_READERS-constant"></a>
Messages that yield the text of a chat response, tried in order

## Public Class Methods
### `embedding_from_ivar(response)` <a id="method-c-embedding_from_ivar"></a> <a id="embedding_from_ivar-class_method"></a>
Last resort for response objects that expose no reader: their
- **`@param`** `response` [Object]
- **`@raise`** [HTM::EmbeddingError] when there is no usable @vectors
- **`@return`** [Array]

### `extract_embedding(response)` <a id="method-c-extract_embedding"></a> <a id="extract_embedding-class_method"></a>
The embedding in an embed response
- **`@param`** `response` [Array, #vectors, #to_a, #embedding, Object, nil]
- **`@raise`** [HTM::EmbeddingError] when no embedding can be found
- **`@return`** [Array, nil]

### `extract_text(response)` <a id="method-c-extract_text"></a> <a id="extract_text-class_method"></a>
The text of a chat response
- **`@param`** `response` [String, #content, #text, Object, nil]
- **`@return`** [String]

### `first_vector(vectors)` <a id="method-c-first_vector"></a> <a id="first_vector-class_method"></a>
The first vector of a batch, or the vectors themselves when not nested
- **`@param`** `vectors` [Object]
- **`@return`** [Object]

### `parse_propositions(text)` <a id="method-c-parse_propositions"></a> <a id="parse_propositions-class_method"></a>
One proposition per non-empty line, without list bullets
- **`@param`** `text` [String]
- **`@return`** [Array<String>]

### `reader_for(response, readers)` <a id="method-c-reader_for"></a> <a id="reader_for-class_method"></a>
The first of `readers` that `response` answers
- **`@param`** `response` [Object]
- **`@param`** `readers` [Enumerable<Symbol>]
- **`@return`** [Symbol, nil]

### `ruby_llm_context(timeout)` <a id="method-c-ruby_llm_context"></a> <a id="ruby_llm_context-class_method"></a>
Per-call ruby_llm context, so concurrent embedding, tag and proposition calls
don't overwrite each other's global request_timeout

## Public Instance Methods
### `build_default_embedding_generator()` <a id="method-i-build_default_embedding_generator"></a> <a id="build_default_embedding_generator-instance_method"></a>
Not documented.

### `build_default_logger()` <a id="method-i-build_default_logger"></a> <a id="build_default_logger-instance_method"></a>
Not documented.

### `build_default_proposition_extractor()` <a id="method-i-build_default_proposition_extractor"></a> <a id="build_default_proposition_extractor-instance_method"></a>
Not documented.

### `build_default_tag_extractor()` <a id="method-i-build_default_tag_extractor"></a> <a id="build_default_tag_extractor-instance_method"></a>
Not documented.

### `build_default_token_counter()` <a id="method-i-build_default_token_counter"></a> <a id="build_default_token_counter-instance_method"></a>
Not documented.

### `build_proposition_extraction_prompt(text)` <a id="method-i-build_proposition_extraction_prompt"></a> <a id="build_proposition_extraction_prompt-instance_method"></a>
Not documented.

### `build_proposition_system_prompt()` <a id="method-i-build_proposition_system_prompt"></a> <a id="build_proposition_system_prompt-instance_method"></a>
Not documented.

### `build_tag_extraction_prompt(text, existing_ontology)` <a id="method-i-build_tag_extraction_prompt"></a> <a id="build_tag_extraction_prompt-instance_method"></a>

Prompt Builders

### `build_tag_system_prompt()` <a id="method-i-build_tag_system_prompt"></a> <a id="build_tag_system_prompt-instance_method"></a>
Not documented.

### `parse_tag_response(text)` <a id="method-i-parse_tag_response"></a> <a id="parse_tag_response-instance_method"></a>
Not documented.
