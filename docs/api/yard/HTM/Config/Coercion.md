# Module HTM::Config::Coercion <a id="module-HTM-Config-Coercion"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/config/coercion.rb |

Type coercion run when the config loads: nested values from env vars and YAML
arrive as Strings or Hashes and are turned into the types the rest of HTM
reads

## Constants
### `BOOLEAN_SETTINGS` <a id="constant-BOOLEAN_SETTINGS"></a> <a id="BOOLEAN_SETTINGS-constant"></a>
Nested boolean settings, as section => key

### `BOOLEAN_STRINGS` <a id="constant-BOOLEAN_STRINGS"></a> <a id="BOOLEAN_STRINGS-constant"></a>
String spellings accepted for nested boolean env vars

### `DATABASE_INTEGERS` <a id="constant-DATABASE_INTEGERS"></a> <a id="DATABASE_INTEGERS-constant"></a>
Database settings that must be Integers

### `PROVIDER_SECTIONS` <a id="constant-PROVIDER_SECTIONS"></a> <a id="PROVIDER_SECTIONS-constant"></a>
Provider sections that hold credentials

## Public Class Methods
### `convert_in_place(section, key, converter)` <a id="method-c-convert_in_place"></a> <a id="convert_in_place-class_method"></a>
Replace a section value with its converted form, leaving the section untouched
when conversion changes nothing (so absent keys stay absent)
- **`@param`** `section` [MywayConfig::ConfigSection]
- **`@param`** `key` [Symbol]
- **`@param`** `converter` [#call] e.g. Coercion.method(:to_integer)
- **`@return`** [void]

### `to_boolean(value)` <a id="method-c-to_boolean"></a> <a id="to_boolean-class_method"></a>
- **`@param`** `value` [Object] a setting value
- **`@return`** [Boolean, Object] true/false for a known boolean spelling, else the value unchanged

### `to_integer(value)` <a id="method-c-to_integer"></a> <a id="to_integer-class_method"></a>
- **`@param`** `value` [Object] a setting value
- **`@return`** [Integer, Object] the value as an Integer, or nil/Integer values unchanged

### `wrap_provider_hashes(sections)` <a id="method-c-wrap_provider_hashes"></a> <a id="wrap_provider_hashes-class_method"></a>
Turn provider sections that arrived as Hashes into ConfigSections, so
providers.openai.api_key works for every source
- **`@param`** `sections` [MywayConfig::ConfigSection, Object] the providers section
- **`@return`** [void]

## Public Instance Methods
### `coerce_booleans()` <a id="method-i-coerce_booleans"></a> <a id="coerce_booleans-instance_method"></a>
Nested env vars (HTM_PROPOSITION__ENABLED=false) arrive as strings; "false" is
truthy, so map the common spellings to real booleans.

### `coerce_database_integers()` <a id="method-i-coerce_database_integers"></a> <a id="coerce_database_integers-instance_method"></a>
Not documented.

### `coerce_nested_types()` <a id="method-i-coerce_nested_types"></a> <a id="coerce_nested_types-instance_method"></a>
Not documented.

### `coerce_provider_sections()` <a id="method-i-coerce_provider_sections"></a> <a id="coerce_provider_sections-instance_method"></a>
Not documented.
