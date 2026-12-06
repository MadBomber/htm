# Module HTM::Config::Coercion <a id="module-HTM-Config-Coercion"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/config/coercion.rb |

Type coercion run when the config loads: nested values from env vars
(HTM_PROPOSITION__MIN_WORDS=3) arrive as Strings and provider sections from
YAML as Hashes. Every nested setting whose bundled default
(lib/htm/config/defaults.yml) is an Integer, Float or boolean is turned into
that type, so the rest of HTM never compares an Integer with "3".

## Constants
### `BOOLEAN_STRINGS` <a id="constant-BOOLEAN_STRINGS"></a> <a id="BOOLEAN_STRINGS-constant"></a>
String spellings accepted for boolean settings

### `PROVIDER_SECTIONS` <a id="constant-PROVIDER_SECTIONS"></a> <a id="PROVIDER_SECTIONS-constant"></a>
Provider sections that hold credentials

## Public Class Methods
### `bundled_typed_settings(defaults_path)` <a id="method-c-bundled_typed_settings"></a> <a id="bundled_typed_settings-class_method"></a>
The bundled defaults' typed nested settings, read once
- **`@param`** `defaults_path` [String] lib/htm/config/defaults.yml
- **`@return`** [Array<TypedSetting>]

### `convert_in_place(section, key, converter)` <a id="method-c-convert_in_place"></a> <a id="convert_in_place-class_method"></a>
Replace a section value with its converted form, leaving the section untouched
when conversion changes nothing (so absent keys stay absent)
- **`@param`** `section` [MywayConfig::ConfigSection, Hash]
- **`@param`** `key` [Symbol]
- **`@param`** `converter` [#call] e.g. setting.method(:convert)
- **`@return`** [void]

### `section_at(config, path)` <a id="method-c-section_at"></a> <a id="section_at-class_method"></a>
The section at `path` below `config`, or nil when one is missing
- **`@param`** `config` [HTM::Config]
- **`@param`** `path` [Array<Symbol>] e.g. [:robots, :archivist]
- **`@return`** [MywayConfig::ConfigSection, Hash, nil]

### `typed_settings(defaults, path = [])` <a id="method-c-typed_settings"></a> <a id="typed_settings-class_method"></a>
Every nested setting whose default is an Integer, Float or boolean
- **`@param`** `defaults` [Hash] the bundled defaults section (String keys)
- **`@param`** `path` [Array<Symbol>] sections above +defaults+
- **`@return`** [Array<TypedSetting>]

### `wrap_provider_hashes(sections)` <a id="method-c-wrap_provider_hashes"></a> <a id="wrap_provider_hashes-class_method"></a>
Turn provider sections that arrived as Hashes into ConfigSections, so
providers.openai.api_key works for every source
- **`@param`** `sections` [MywayConfig::ConfigSection, Object] the providers section
- **`@return`** [void]

## Public Instance Methods
### `coerce_nested_types()` <a id="method-i-coerce_nested_types"></a> <a id="coerce_nested_types-instance_method"></a>
Not documented.

### `coerce_typed_settings()` <a id="method-i-coerce_typed_settings"></a> <a id="coerce_typed_settings-instance_method"></a>
- **`@raise`** [HTM::ConfigurationError] naming the env var whose value is not of its setting's type
