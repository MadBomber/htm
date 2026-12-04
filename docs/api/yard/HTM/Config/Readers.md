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
