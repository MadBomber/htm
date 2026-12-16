# Module HTM::Config::Builder <a id="module-HTM-Config-Builder"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/config/builder.rb |

Builds HTM's default logger, token counter and RubyLLM-backed callables
(embedding generator, tag extractor, proposition extractor, entity extractor),
and parses the LLM responses they get back

## Constants
### `DISAMBIGUATION_CONTEXT_LENGTH` <a id="constant-DISAMBIGUATION_CONTEXT_LENGTH"></a> <a id="DISAMBIGUATION_CONTEXT_LENGTH-constant"></a>
Characters of the surrounding text an entity disambiguation prompt shows

### `EMBEDDING_READERS` <a id="constant-EMBEDDING_READERS"></a> <a id="EMBEDDING_READERS-constant"></a>
Messages that yield an embedding from a response object, tried in order, each
with how to finish the value it returns

### `PROPOSITION_BLANKS` <a id="constant-PROPOSITION_BLANKS"></a> <a id="PROPOSITION_BLANKS-constant"></a>
What a proposition prompt placeholder shows when its value is missing

### `TEXT_READERS` <a id="constant-TEXT_READERS"></a> <a id="TEXT_READERS-constant"></a>
Messages that yield the text of a chat response, tried in order

## Public Class Methods
### `bullet_lines(items)` <a id="method-c-bullet_lines"></a> <a id="bullet_lines-class_method"></a>
One "- item" line per non-blank item
- **`@param`** `items` [Array<String>, String, nil]
- **`@return`** [String]

### `candidate_line(candidate)` <a id="method-c-candidate_line"></a> <a id="candidate_line-class_method"></a>
"- id 42: Alice Chen (also: Dr. Chen) - description" for one candidate entity
- **`@param`** `candidate` [Hash] id:, name:, aliases:, description:
- **`@return`** [String]

### `embedding_from_ivar(response)` <a id="method-c-embedding_from_ivar"></a> <a id="embedding_from_ivar-class_method"></a>
Last resort for response objects that expose no reader: their
- **`@param`** `response` [Object]
- **`@raise`** [HTM::EmbeddingError] when there is no usable @vectors
- **`@return`** [Array]

### `entity_lines(entities)` <a id="method-c-entity_lines"></a> <a id="entity_lines-class_method"></a>
One "- type: name; name" line per entity type that has names
- **`@param`** `entities` [Hash{String => Array<String>}, nil] known entity names by type
- **`@return`** [Array<String>]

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

### `observed_on(date)` <a id="method-c-observed_on"></a> <a id="observed_on-class_method"></a>
A date as the proposition prompt shows it, with its weekday so that "last
Friday" can be counted from it
- **`@param`** `date` [Time, Date, String, nil] a String is shown as given
- **`@return`** [String] e.g. "2026-12-15 (Tuesday)"; "" for nil

### `parse_propositions(text)` <a id="method-c-parse_propositions"></a> <a id="parse_propositions-class_method"></a>
One proposition per non-empty line, without list bullets
- **`@param`** `text` [String]
- **`@return`** [Array<String>]

### `proposition_prompt_values(context)` <a id="method-c-proposition_prompt_values"></a> <a id="proposition_prompt_values-class_method"></a>
The values of the proposition prompt's context placeholders, each as the text
the prompt shows
- **`@param`** `context` [Hash, nil] preceding_context:, observed_on:, speaker:,
existing: (see HTM::PropositionContext); Symbol or String keys, any may be missing
- **`@return`** [Hash{Symbol => String}] one entry per key of PROPOSITION_BLANKS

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

### `build_default_entity_disambiguator()` <a id="method-i-build_default_entity_disambiguator"></a> <a id="build_default_entity_disambiguator-instance_method"></a>
The default entity disambiguator returns the model's reply as text (a
candidate's id, or NONE); HTM::EntityDisambiguator reads it

### `build_default_entity_extractor()` <a id="method-i-build_default_entity_extractor"></a> <a id="build_default_entity_extractor-instance_method"></a>
The default entity extractor returns the model's reply as text;
HTM::EntityService parses and validates it

### `build_default_logger()` <a id="method-i-build_default_logger"></a> <a id="build_default_logger-instance_method"></a>
Not documented.

### `build_default_proposition_extractor()` <a id="method-i-build_default_proposition_extractor"></a> <a id="build_default_proposition_extractor-instance_method"></a>
The default proposition extractor. Its second argument is what
HTM::PropositionContext knows about the text (preceding_context:,
observed_on:, speaker:, existing:); it fills the prompt's placeholders.

### `build_default_tag_extractor()` <a id="method-i-build_default_tag_extractor"></a> <a id="build_default_tag_extractor-instance_method"></a>
Not documented.

### `build_default_token_counter()` <a id="method-i-build_default_token_counter"></a> <a id="build_default_token_counter-instance_method"></a>
Not documented.

### `build_entity_context(existing_entities)` <a id="method-i-build_entity_context"></a> <a id="build_entity_context-instance_method"></a>
What the entity prompt says about the entities already known
- **`@param`** `existing_entities` [Hash{String => Array<String>}, nil]
- **`@return`** [String]

### `build_entity_disambiguation_prompt(mention, context, candidates)` <a id="method-i-build_entity_disambiguation_prompt"></a> <a id="build_entity_disambiguation_prompt-instance_method"></a>
- **`@param`** `mention` [Hash] name:, type:, surface_text: of the mention to resolve
- **`@param`** `context` [String] the text the mention was found in
- **`@param`** `candidates` [Array<Hash>] id:, name:, aliases:, description: of each known entity it may be
- **`@return`** [String]

### `build_entity_extraction_prompt(text, existing_entities = {})` <a id="method-i-build_entity_extraction_prompt"></a> <a id="build_entity_extraction_prompt-instance_method"></a>
- **`@param`** `text` [String] the content to find entities in
- **`@param`** `existing_entities` [Hash{String => Array<String>}] known entity names by type
- **`@return`** [String]

### `build_entity_system_prompt()` <a id="method-i-build_entity_system_prompt"></a> <a id="build_entity_system_prompt-instance_method"></a>
Not documented.

### `build_proposition_extraction_prompt(text, context = {})` <a id="method-i-build_proposition_extraction_prompt"></a> <a id="build_proposition_extraction_prompt-instance_method"></a>
The proposition prompt for `text`. A template that leaves a placeholder out (a
prompt written before the placeholder existed, with only %{text}) is filled
just the same: the unused values are ignored.
- **`@param`** `text` [String] the content to extract propositions from
- **`@param`** `context` [Hash, nil] see Builder.proposition_prompt_values
- **`@return`** [String]

### `build_proposition_system_prompt()` <a id="method-i-build_proposition_system_prompt"></a> <a id="build_proposition_system_prompt-instance_method"></a>
Not documented.

### `build_tag_extraction_prompt(text, existing_ontology)` <a id="method-i-build_tag_extraction_prompt"></a> <a id="build_tag_extraction_prompt-instance_method"></a>

Prompt Builders

### `build_tag_system_prompt()` <a id="method-i-build_tag_system_prompt"></a> <a id="build_tag_system_prompt-instance_method"></a>
Not documented.

### `entity_reply(system_prompt, prompt)` <a id="method-i-entity_reply"></a> <a id="entity_reply-instance_method"></a>
The entity model's reply to `prompt`, as text
- **`@param`** `system_prompt` [String]
- **`@param`** `prompt` [String]
- **`@return`** [String]

### `parse_tag_response(text)` <a id="method-i-parse_tag_response"></a> <a id="parse_tag_response-instance_method"></a>
Not documented.

### `with_entity_note(taxonomy_context)` <a id="method-i-with_entity_note"></a> <a id="with_entity_note-instance_method"></a>
The tag prompt's taxonomy context; while entity extraction is enabled it also
tells the model to leave named people, organizations and places to the
entities
- **`@param`** `taxonomy_context` [String]
- **`@return`** [String]
