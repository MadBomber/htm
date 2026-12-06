# Module HTM::Database::SchemaFile <a id="module-HTM-Database-SchemaFile"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/database.rb |

db/schema.sql: written with pg_dump, loaded with psql

## Constants
### `CONTENT_START` <a id="constant-CONTENT_START"></a> <a id="CONTENT_START-constant"></a>
The first line of pg_dump output worth keeping

### `HEADER` <a id="constant-HEADER"></a> <a id="HEADER-constant"></a>
Written above the dump

### `NOISE` <a id="constant-NOISE"></a> <a id="NOISE-constant"></a>
pg_dump lines left out; restrict and unrestrict carry a random token that
changes on every dump

### `PATH` <a id="constant-PATH"></a> <a id="PATH-constant"></a>
Not documented.

## Public Class Methods
### `apply(config)` <a id="method-c-apply"></a> <a id="apply-class_method"></a>
Load PATH into the database `config` names
- **`@param`** `config` [Hash] PG-style connection config
- **`@return`** [void]

### `clean(schema_dump)` <a id="method-c-clean"></a> <a id="clean-class_method"></a>
Clean up pg_dump output to make it more readable: a header, nothing before the
first statement, no SET lines or extension comments
- **`@param`** `schema_dump` [String] Raw pg_dump output
- **`@return`** [String] Cleaned schema

### `connection_args(config)` <a id="method-c-connection_args"></a> <a id="connection_args-class_method"></a>
- **`@return`** [Array<String>] host, port, user and database options for pg_dump and psql

### `dump(config)` <a id="method-c-dump"></a> <a id="dump-class_method"></a>
Dump the schema of the database `config` names to PATH
- **`@param`** `config` [Hash] PG-style connection config
- **`@return`** [void]

### `dump_command(config)` <a id="method-c-dump_command"></a> <a id="dump_command-class_method"></a>
- **`@return`** [Array<String>] the pg_dump command line

### `fail_with(*lines)` <a id="method-c-fail_with"></a> <a id="fail_with-class_method"></a>
Print `lines` and exit with status 1

### `load_command(config)` <a id="method-c-load_command"></a> <a id="load_command-class_method"></a>
- **`@return`** [Array<String>] the psql command line loading PATH; it stops
at the first failing statement and exits non-zero

### `password_env(config)` <a id="method-c-password_env"></a> <a id="password_env-class_method"></a>
- **`@return`** [Hash] the environment passing the password to pg_dump and psql
