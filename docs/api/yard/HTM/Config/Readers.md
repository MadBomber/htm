# Module HTM::Config::Readers <a id="module-HTM-Config-Readers"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/config/readers.rb |

Convenience readers for common nested settings, declared as data

Each reader returns one value from a config section, converted to the type HTM
expects:

    config.embedding_provider  # => embedding.provider as a Symbol
    config.chunk_size          # => chunking.chunk_size as an Integer
    config.openai_api_key      # => providers.openai.api_key

## Constants
### `PROVIDER_READERS` <a id="constant-PROVIDER_READERS"></a> <a id="PROVIDER_READERS-constant"></a>
reader => [provider, key, default]

### `SECTION_READERS` <a id="constant-SECTION_READERS"></a> <a id="SECTION_READERS-constant"></a>
reader => [section, key, conversion]

### `TO_F` <a id="constant-TO_F"></a> <a id="TO_F-constant"></a>
Not documented.

### `TO_I` <a id="constant-TO_I"></a> <a id="TO_I-constant"></a>
Not documented.

### `TO_SYM` <a id="constant-TO_SYM"></a> <a id="TO_SYM-constant"></a>
Conversions applied to raw setting values

## Public Class Methods
### `list(value)` <a id="method-c-list"></a> <a id="list-class_method"></a>
A list as YAML gives it, or a comma- or space-separated String as an
environment variable does
- **`@param`** `value` [Array, String, nil]
- **`@return`** [Array<String>]

### `type_list(value)` <a id="method-c-type_list"></a> <a id="type_list-class_method"></a>
A list setting as type names, whether it was given as a list or as one
comma-separated String (the env var form)
- **`@param`** `value` [Array, String, Symbol, nil]
- **`@return`** [Array<String>] lowercase, words joined by "_", no blanks or repeats

## Public Instance Methods
### `entity_model()` <a id="method-i-entity_model"></a> <a id="entity_model-instance_method"></a>
- **`@return`** [String] entity.model, else the tag model

### `entity_provider()` <a id="method-i-entity_provider"></a> <a id="entity_provider-instance_method"></a>
- **`@return`** [Symbol, nil] entity.provider, else the tag provider

### `entity_types()` <a id="method-i-entity_types"></a> <a id="entity_types-instance_method"></a>
- **`@return`** [Array<String>] the entity types to extract: entity.types then entity.custom_types
