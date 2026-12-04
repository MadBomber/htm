# Class HTM::Config <a id="class-HTM-Config"></a>

|  |  |
| --- | --- |
| **Inherits** | MywayConfig::Base |
| **Includes** | [HTM::Config::Builder](Config/Builder.md), [HTM::Config::Coercion](Config/Coercion.md), [HTM::Config::Database](Config/Database.md), [HTM::Config::Readers](Config/Readers.md), [HTM::Config::Validator](Config/Validator.md) |
| **Defined in** | lib/htm/config.rb, lib/htm/config/builder.rb, lib/htm/config/readers.rb, lib/htm/config/coercion.rb, lib/htm/config/database.rb, lib/htm/config/validator.rb, lib/htm/config/ruby_llm_settings.rb |

HTM Configuration using Anyway Config

Schema is defined in lib/htm/config/defaults.yml (single source of truth)
Configuration uses nested sections for better organization:
    - HTM.config.database.host
    - HTM.config.embedding.provider
    - HTM.config.providers.openai.api_key

Configuration sources (lowest to highest priority):
1.  Bundled defaults: lib/htm/config/defaults.yml (ships with gem)
2.  XDG user config:
    *   ~/Library/Application Support/htm/htm.yml (macOS only)
    *   ~/.config/htm/htm.yml (XDG default)
    *   $XDG_CONFIG_HOME/htm/htm.yml (if XDG_CONFIG_HOME is set)
3.  Project config: ./config/htm.yml (environment-specific)
4.  Local overrides: ./config/htm.local.yml (gitignored)
5.  Environment variables (HTM_*)
6.  Explicit values passed to configure block

**@example Configure with environment variables**
```ruby
export HTM_EMBEDDING__PROVIDER=openai
export HTM_EMBEDDING__MODEL=text-embedding-3-small
export HTM_PROVIDERS__OPENAI__API_KEY=sk-xxx
```

**@example Configure with XDG user config (~/.config/htm/htm.yml)**
```ruby
embedding:
  provider: lms
  model: text-embedding-nomic-embed-text-v1.5
providers:
  lms:
    url: http://localhost:1234/v1
```

**@example Configure with Ruby block**
```ruby
HTM.configure do |config|
  config.embedding.provider = :openai
  config.embedding.model = 'text-embedding-3-small'
end
```

## Constants
### `CALLABLE_SETTINGS` <a id="constant-CALLABLE_SETTINGS"></a> <a id="CALLABLE_SETTINGS-constant"></a>
Callables and the logger: set in Ruby (HTM.configure), never loaded from
config sources

### `DEFAULT_DIMENSIONS` <a id="constant-DEFAULT_DIMENSIONS"></a> <a id="DEFAULT_DIMENSIONS-constant"></a>
Default embedding dimensions by provider

### `PROVIDER_GEMS` <a id="constant-PROVIDER_GEMS"></a> <a id="PROVIDER_GEMS-constant"></a>
Provider gems that register themselves with RubyLLM when required

## Public Class Methods
### `active_xdg_config_file()` <a id="method-c-active_xdg_config_file"></a> <a id="active_xdg_config_file-class_method"></a>
Not documented.

### `env()` <a id="method-c-env"></a> <a id="env-class_method"></a>
Not documented.

### `load_ruby_llm!()` <a id="method-c-load_ruby_llm-21"></a> <a id="load_ruby_llm!-class_method"></a>
Loads RubyLLM and registers the provider gems that are not built in

### `merge_sources(base_config)` <a id="method-c-merge_sources"></a> <a id="merge_sources-class_method"></a>
Deep-merge every enabled loader's values, with Symbol keys, into `base_config`
under HTM's environment (see #load_from_sources)
- **`@param`** `base_config` [Hash]
- **`@return`** [Hash] base_config

### `openai_api_base(url)` <a id="method-c-openai_api_base"></a> <a id="openai_api_base-class_method"></a>
An OpenAI-compatible base URL ending in /v1, as the lms and apfel providers
expect
- **`@param`** `url` [String] e.g. http://localhost:1234 or http://localhost:1234/v1/
- **`@return`** [String]

### `symbolize_keys_deep(value)` <a id="method-c-symbolize_keys_deep"></a> <a id="symbolize_keys_deep-class_method"></a>
Hash keys as Symbols, all the way down
- **`@param`** `value` [Object]
- **`@return`** [Object]

### `valid_environment?()` <a id="method-c-valid_environment-3F"></a> <a id="valid_environment?-class_method"></a>
Check if current environment is valid (defined in config)
- **`@return`** [Boolean] true if environment has a config section

### `validate_environment!()` <a id="method-c-validate_environment-21"></a> <a id="validate_environment!-class_method"></a>
Validate that the current environment is configured
- **`@raise`** [HTM::ConfigurationError] if environment is invalid
- **`@return`** [true] if environment is valid

### `with_environment(env)` <a id="method-c-with_environment"></a> <a id="with_environment-class_method"></a>
Runs the block with Anyway::Settings.current_environment set to `env`
- **`@param`** `env` [String]
- **`@return`** [Object] the block's value

### `xdg_config_file()` <a id="method-c-xdg_config_file"></a> <a id="xdg_config_file-class_method"></a>
Not documented.

### `xdg_config_paths()` <a id="method-c-xdg_config_paths"></a> <a id="xdg_config_paths-class_method"></a>

XDG Config Path Helpers

## Public Instance Methods
### `actual_database_name()` <a id="method-i-actual_database_name"></a> <a id="actual_database_name-instance_method"></a>
Extract the actual database name from URL or config
- **`@return`** [String, nil] the database name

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

### `coerce_database_integers()` <a id="method-i-coerce_database_integers"></a> <a id="coerce_database_integers-instance_method"></a>
Not documented.

### `coerce_nested_types()` <a id="method-i-coerce_nested_types"></a> <a id="coerce_nested_types-instance_method"></a>
Not documented.

### `coerce_proposition_enabled()` <a id="method-i-coerce_proposition_enabled"></a> <a id="coerce_proposition_enabled-instance_method"></a>
Nested env vars (HTM_PROPOSITION__ENABLED=false) arrive as strings; "false" is
truthy, so map the common spellings to real booleans.

### `coerce_provider_sections()` <a id="method-i-coerce_provider_sections"></a> <a id="coerce_provider_sections-instance_method"></a>
Not documented.

### `configure_ruby_llm(provider = nil)` <a id="method-i-configure_ruby_llm"></a> <a id="configure_ruby_llm-instance_method"></a>
Not documented.

### `database_config()` <a id="method-i-database_config"></a> <a id="database_config-instance_method"></a>
Not documented.

### `database_configured?()` <a id="method-i-database_configured-3F"></a> <a id="database_configured?-instance_method"></a>
- **`@return`** [Boolean]

### `database_host()` <a id="method-i-database_host"></a> <a id="database_host-instance_method"></a>
- **`@return`** [String, nil] the database host

### `database_name()` <a id="method-i-database_name"></a> <a id="database_name-instance_method"></a>
- **`@return`** [String, nil] the database name

### `database_password()` <a id="method-i-database_password"></a> <a id="database_password-instance_method"></a>
- **`@return`** [String, nil] the database password

### `database_port()` <a id="method-i-database_port"></a> <a id="database_port-instance_method"></a>
- **`@return`** [Integer, nil] the database port

### `database_url()` <a id="method-i-database_url"></a> <a id="database_url-instance_method"></a>
Database convenience methods

### `database_user()` <a id="method-i-database_user"></a> <a id="database_user-instance_method"></a>
- **`@return`** [String, nil] the database user

### `environment()` <a id="method-i-environment"></a> <a id="environment-instance_method"></a>
NOTE: test?, development?, production? are auto-generated by MywayConfig::Base
based on environment keys in defaults.yml

### `expected_database_name()` <a id="method-i-expected_database_name"></a> <a id="expected_database_name-instance_method"></a>
Returns the expected database name based on service.name and environment
- **`@return`** [String] expected database name in format "{service_name}_{environment}"

**`@example`**
```ruby
config.service.name = "htm"
HTM_ENV = "test"
config.expected_database_name  # => "htm_test"
```

### `initialize()` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@return`** [Config] a new instance of Config
- **`@see`** `MywayConfig::Base#initialize`

### `load_from_sources(base_config)` <a id="method-i-load_from_sources"></a> <a id="load_from_sources-instance_method"></a>
Merges the config sources (bundled defaults, XDG file, project file, HTM_* env
vars) with every key a Symbol. The env loader yields String keys while the
file loaders yield Symbols; merged as-is, "proposition" from one
HTM_PROPOSITION__* variable sat beside :proposition from the XDG file and
replaced that whole section on assignment.

The loaders also run under HTM's environment (HTM_ENV first): myway_config's
defaults loader knows only RAILS_ENV and RACK_ENV, so under HTM_ENV=test it
handed back the development section.

Both fixes are upstream in MadBomber/myway_config#3; drop this override once a
myway_config release carries them.

### `parse_database_url()` <a id="method-i-parse_database_url"></a> <a id="parse_database_url-instance_method"></a>
Parse database URL into component hash
- **`@return`** [Hash, nil] parsed components or nil if no URL

### `parse_tag_response(text)` <a id="method-i-parse_tag_response"></a> <a id="parse_tag_response-instance_method"></a>
Not documented.

### `reset_to_defaults()` <a id="method-i-reset_to_defaults"></a> <a id="reset_to_defaults-instance_method"></a>
Not documented.

### `valid_database_name?()` <a id="method-i-valid_database_name-3F"></a> <a id="valid_database_name?-instance_method"></a>
Check if the database name matches the expected convention
- **`@return`** [Boolean] true if database name matches expected

### `valid_environment?()` <a id="method-i-valid_environment-3F"></a> <a id="valid_environment?-instance_method"></a>
Instance method delegates
- **`@return`** [Boolean]

### `validate!()` <a id="method-i-validate-21"></a> <a id="validate!-instance_method"></a>
Not documented.

### `validate_callables()` <a id="method-i-validate_callables"></a> <a id="validate_callables-instance_method"></a>
- **`@raise`** [HTM::ValidationError]

### `validate_config()` <a id="method-i-validate_config"></a> <a id="validate_config-instance_method"></a>
Not documented.

### `validate_database!()` <a id="method-i-validate_database-21"></a> <a id="validate_database!-instance_method"></a>
Validate that database is configured for the current environment
- **`@raise`** [HTM::ConfigurationError] if database is not configured
- **`@return`** [true] if database is configured

### `validate_database_name!()` <a id="method-i-validate_database_name-21"></a> <a id="validate_database_name!-instance_method"></a>
Validate that the database name follows the naming convention

Database names must be: {service_name}_{environment}
- **`@raise`** [HTM::ConfigurationError] if database name doesn't match expected
- **`@return`** [true] if database name is valid

**@example Valid configurations**
```ruby
HTM_ENV=test, service.name=htm, database=htm_test        # OK
HTM_ENV=production, service.name=payroll, database=payroll_production  # OK
```

**@example Invalid configurations (will raise)**
```ruby
HTM_ENV=test, service.name=htm, database=htm_production  # Wrong environment
HTM_ENV=test, service.name=htm, database=payroll_test    # Wrong service
HTM_ENV=test, service.name=htm, database=mydb            # Wrong format
```

### `validate_environment!()` <a id="method-i-validate_environment-21"></a> <a id="validate_environment!-instance_method"></a>
Not documented.

### `validate_job_backend()` <a id="method-i-validate_job_backend"></a> <a id="validate_job_backend-instance_method"></a>
Not documented.

### `validate_logger()` <a id="method-i-validate_logger"></a> <a id="validate_logger-instance_method"></a>
- **`@raise`** [HTM::ValidationError]

### `validate_provider(name, value)` <a id="method-i-validate_provider"></a> <a id="validate_provider-instance_method"></a>
Not documented.

### `validate_providers()` <a id="method-i-validate_providers"></a> <a id="validate_providers-instance_method"></a>
Not documented.

### `validate_relevance_weights()` <a id="method-i-validate_relevance_weights"></a> <a id="validate_relevance_weights-instance_method"></a>
Not documented.

### `validate_settings!()` <a id="method-i-validate_settings-21"></a> <a id="validate_settings!-instance_method"></a>
Not documented.

### `validate_week_start()` <a id="method-i-validate_week_start"></a> <a id="validate_week_start-instance_method"></a>
Not documented.
