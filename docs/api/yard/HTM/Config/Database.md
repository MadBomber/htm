# Module HTM::Config::Database <a id="module-HTM-Config-Database"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/config/database.rb |

HTM::Config's database settings: the database.url / database.* components
(kept in step with each other at load time), the {service_name}_{environment}
naming rule, and the connection hash HTM::SequelConfig connects with. Mixed
into HTM::Config.

## Constants
### `COMPONENT_DEFAULTS` <a id="constant-COMPONENT_DEFAULTS"></a> <a id="COMPONENT_DEFAULTS-constant"></a>
Component values that are defaults rather than configuration

## Public Class Methods
### `connection_config(uri, **settings)` <a id="method-c-connection_config"></a> <a id="connection_config-class_method"></a>
The connection hash (see #database_config) for a database URL
- **`@param`** `uri` [URI::Generic] a postgresql:// URL
- **`@param`** `settings` [Hash] pool:, timeout:, statement_timeout:, sslmode:
- **`@return`** [Hash] nil values left out

### `decode_credential(value)` <a id="method-c-decode_credential"></a> <a id="decode_credential-class_method"></a>
Percent-decode a user or password read from a URL's userinfo

### `url_components(uri)` <a id="method-c-url_components"></a> <a id="url_components-class_method"></a>
The parts of a database URL
- **`@param`** `uri` [URI::Generic] a postgresql:// URL
- **`@return`** [Hash] host, port, name, user, password, sslmode (nil parts left out)

## Public Instance Methods
### `actual_database_name()` <a id="method-i-actual_database_name"></a> <a id="actual_database_name-instance_method"></a>
Extract the actual database name from URL or config
- **`@return`** [String, nil] the database name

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

### `expected_database_name()` <a id="method-i-expected_database_name"></a> <a id="expected_database_name-instance_method"></a>
Returns the expected database name based on service.name and environment
- **`@return`** [String] expected database name in format "{service_name}_{environment}"

**`@example`**
```ruby
config.service.name = "htm"
HTM_ENV = "test"
config.expected_database_name  # => "htm_test"
```

### `parse_database_url()` <a id="method-i-parse_database_url"></a> <a id="parse_database_url-instance_method"></a>
Parse database URL into component hash
- **`@return`** [Hash, nil] parsed components or nil if no URL

### `valid_database_name?()` <a id="method-i-valid_database_name-3F"></a> <a id="valid_database_name?-instance_method"></a>
Check if the database name matches the expected convention
- **`@return`** [Boolean] true if database name matches expected

### `validate_database!()` <a id="method-i-validate_database-21"></a> <a id="validate_database!-instance_method"></a>
Validate that database is configured for the current environment
- **`@raise`** [HTM::ConfigurationError] if database is not configured
- **`@return`** [true] if database is configured

### `validate_database_name!(actual = actual_database_name)` <a id="method-i-validate_database_name-21"></a> <a id="validate_database_name!-instance_method"></a>
Validate that the database name follows the naming convention. Runs before
every connection (#database_config, HTM::Database), so HTM never reads or
writes another environment's database.

Database names must be: {service_name}_{environment}
- **`@param`** `actual` [String, nil] the name to check (default: the configured one)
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
