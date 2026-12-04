# Module HTM::Database::Connection <a id="module-HTM-Database-Connection"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/database.rb |

PG-style connection configs ({ host:, port:, dbname:, user:, password:,
sslmode: }) from a URL, the environment or HTM::Config

## Public Class Methods
### `from_env()` <a id="method-c-from_env"></a> <a id="from_env-class_method"></a>
Build config from individual environment variables
- **`@return`** [Hash, nil] Connection configuration hash, nil without HTM_DATABASE__NAME

### `from_htm_config(db_config)` <a id="method-c-from_htm_config"></a> <a id="from_htm_config-class_method"></a>
- **`@param`** `db_config` [Hash] HTM::Config#database_config
- **`@return`** [Hash] the same settings with PG-style keys

### `from_url(url)` <a id="method-c-from_url"></a> <a id="from_url-class_method"></a>
Parse database connection URL
- **`@param`** `url` [String, nil] Connection URL (e.g., postgresql://user:pass@host:port/dbname)
- **`@raise`** [ArgumentError] If URL format is invalid
- **`@return`** [Hash, nil] Connection configuration hash, nil without a URL

### `validate_uri!(uri)` <a id="method-c-validate_uri-21"></a> <a id="validate_uri!-class_method"></a>
- **`@raise`** [ArgumentError] unless +uri+ is a postgres URL with a host and a database name
