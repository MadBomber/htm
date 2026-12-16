# Module HTM::Config::Validator <a id="module-HTM-Config-Validator"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/config/validator.rb |

Checks on loaded settings (providers, job backend, week start, relevance
weights) and on the callables set in Ruby

## Constants
### `CALLABLES` <a id="constant-CALLABLES"></a> <a id="CALLABLES-constant"></a>
Settings that must be callable

### `SUPPORTED_ENTITY_RESOLUTIONS` <a id="constant-SUPPORTED_ENTITY_RESOLUTIONS"></a> <a id="SUPPORTED_ENTITY_RESOLUTIONS-constant"></a>
Not documented.

### `SUPPORTED_JOB_BACKENDS` <a id="constant-SUPPORTED_JOB_BACKENDS"></a> <a id="SUPPORTED_JOB_BACKENDS-constant"></a>
Not documented.

### `SUPPORTED_PROVIDERS` <a id="constant-SUPPORTED_PROVIDERS"></a> <a id="SUPPORTED_PROVIDERS-constant"></a>
Not documented.

### `SUPPORTED_WEEK_STARTS` <a id="constant-SUPPORTED_WEEK_STARTS"></a> <a id="SUPPORTED_WEEK_STARTS-constant"></a>
Not documented.

### `SUPPORTED_WRITE_GATE_MODES` <a id="constant-SUPPORTED_WRITE_GATE_MODES"></a> <a id="SUPPORTED_WRITE_GATE_MODES-constant"></a>
Not documented.

## Public Class Methods
### `choice_error(name, value, choices)` <a id="method-c-choice_error"></a> <a id="choice_error-class_method"></a>
The error for a value outside its allowed choices
- **`@param`** `name` [#to_s] setting name for the message
- **`@param`** `value` [Object]
- **`@param`** `choices` [Array<Symbol>]
- **`@return`** [String, nil] the message, or nil when value is allowed

### `implements?(object, *messages)` <a id="method-c-implements-3F"></a> <a id="implements?-class_method"></a>
- **`@param`** `object` [Object]
- **`@param`** `messages` [Array<Symbol>]
- **`@return`** [Boolean] whether object has a public method for every message

## Public Instance Methods
### `validate_callables()` <a id="method-i-validate_callables"></a> <a id="validate_callables-instance_method"></a>
- **`@raise`** [HTM::ValidationError]

### `validate_config()` <a id="method-i-validate_config"></a> <a id="validate_config-instance_method"></a>
Not documented.

### `validate_dedup()` <a id="method-i-validate_dedup"></a> <a id="validate_dedup-instance_method"></a>
Not documented.

### `validate_entity_resolution()` <a id="method-i-validate_entity_resolution"></a> <a id="validate_entity_resolution-instance_method"></a>
Not documented.

### `validate_job_backend()` <a id="method-i-validate_job_backend"></a> <a id="validate_job_backend-instance_method"></a>
Not documented.

### `validate_logger()` <a id="method-i-validate_logger"></a> <a id="validate_logger-instance_method"></a>
- **`@raise`** [HTM::ValidationError]

### `validate_profile_limits()` <a id="method-i-validate_profile_limits"></a> <a id="validate_profile_limits-instance_method"></a>
Not documented.

### `validate_provider(name, value)` <a id="method-i-validate_provider"></a> <a id="validate_provider-instance_method"></a>
Not documented.

### `validate_providers()` <a id="method-i-validate_providers"></a> <a id="validate_providers-instance_method"></a>
Not documented.

### `validate_relevance_weights()` <a id="method-i-validate_relevance_weights"></a> <a id="validate_relevance_weights-instance_method"></a>
Not documented.

### `validate_week_start()` <a id="method-i-validate_week_start"></a> <a id="validate_week_start-instance_method"></a>
Not documented.

### `validate_write_gate()` <a id="method-i-validate_write_gate"></a> <a id="validate_write_gate-instance_method"></a>
Not documented.
