# Class HTM::Settings <a id="class-HTM-Settings"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/request_options.rb |

The keyword arguments HTM.new was given

## Attributes
### `db_cache_size` [R] <a id="attribute-i-db_cache_size"></a> <a id="db_cache_size-instance_method"></a>
Returns the value of attribute db_cache_size
- **`@return`** [Object] the current value of db_cache_size

### `db_cache_ttl` [R] <a id="attribute-i-db_cache_ttl"></a> <a id="db_cache_ttl-instance_method"></a>
Returns the value of attribute db_cache_ttl
- **`@return`** [Object] the current value of db_cache_ttl

### `db_config` [R] <a id="attribute-i-db_config"></a> <a id="db_config-instance_method"></a>
Returns the value of attribute db_config
- **`@return`** [Object] the current value of db_config

### `db_pool_size` [R] <a id="attribute-i-db_pool_size"></a> <a id="db_pool_size-instance_method"></a>
Returns the value of attribute db_pool_size
- **`@return`** [Object] the current value of db_pool_size

### `db_query_timeout` [R] <a id="attribute-i-db_query_timeout"></a> <a id="db_query_timeout-instance_method"></a>
Returns the value of attribute db_query_timeout
- **`@return`** [Object] the current value of db_query_timeout

### `robot_name` [R] <a id="attribute-i-robot_name"></a> <a id="robot_name-instance_method"></a>
Returns the value of attribute robot_name
- **`@return`** [Object] the current value of robot_name

### `working_memory_size` [R] <a id="attribute-i-working_memory_size"></a> <a id="working_memory_size-instance_method"></a>
Returns the value of attribute working_memory_size
- **`@return`** [Object] the current value of working_memory_size

## Public Instance Methods
### `build_long_term_memory()` <a id="method-i-build_long_term_memory"></a> <a id="build_long_term_memory-instance_method"></a>
- **`@return`** [HTM::LongTermMemory] Long-term memory built from these settings

### `db_config_or_default()` <a id="method-i-db_config_or_default"></a> <a id="db_config_or_default-instance_method"></a>
- **`@return`** [Hash] The given database config, or HTM::Database.default_config

### `robot_name_or_generated()` <a id="method-i-robot_name_or_generated"></a> <a id="robot_name_or_generated-instance_method"></a>
- **`@return`** [String] The given robot name, or a generated one
