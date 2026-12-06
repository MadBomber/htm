# Class HTM::Config::Coercion::TypedSetting <a id="class-HTM-Config-Coercion-TypedSetting"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/config/coercion.rb |

A nested setting with a typed default: the sections leading to it, its key and
its bundled default

## Attributes
### `default` [R] <a id="attribute-i-default"></a> <a id="default-instance_method"></a>
Returns the value of attribute default
- **`@return`** [Object] the current value of default

### `key` [R] <a id="attribute-i-key"></a> <a id="key-instance_method"></a>
Returns the value of attribute key
- **`@return`** [Object] the current value of key

### `path` [R] <a id="attribute-i-path"></a> <a id="path-instance_method"></a>
Returns the value of attribute path
- **`@return`** [Object] the current value of path

## Public Instance Methods
### `apply_to(config)` <a id="method-i-apply_to"></a> <a id="apply_to-instance_method"></a>
Convert this setting in `config`, when its section exists
- **`@param`** `config` [HTM::Config]
- **`@raise`** [HTM::ConfigurationError] naming the env var when the value is not of the setting's type
- **`@return`** [void]

### `convert(value)` <a id="method-i-convert"></a> <a id="convert-instance_method"></a>
- **`@param`** `value` [Object] the configured value
- **`@raise`** [ArgumentError] for a String that is not of that type
- **`@return`** [Object] value as the default's type; non-Strings unchanged

### `env_var()` <a id="method-i-env_var"></a> <a id="env_var-instance_method"></a>
- **`@return`** [String] the env var that sets it, e.g. HTM_PROPOSITION__MIN_WORDS

### `type_name()` <a id="method-i-type_name"></a> <a id="type_name-instance_method"></a>
- **`@return`** [String] "an Integer", "a Float" or "a boolean"
