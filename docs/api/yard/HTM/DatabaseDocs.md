# Class HTM::DatabaseDocs <a id="class-HTM-DatabaseDocs"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/database_docs.rb |

As-built database documentation for HTM, written by the pgdd gem.

pgdd is built for Rails applications: its CLI boots one and documents its
ActiveRecord models. HTM is a Sequel gem with no models pgdd can read, so this
drives pgdd's library directly: a throwaway ActiveRecord connection for pgdd's
DatabaseInspector, then its Report (Markdown pages) and ErdWriter (Graphviz
diagrams). Only the database is read.

pgdd and activerecord are development dependencies (see Gemfile), loaded only
when docs are generated. Diagrams need Graphviz `dot` on the PATH.

**`@example`**
```ruby
HTM::DatabaseDocs.new(HTM::Database.default_config).call
```

## Constants
### `COMMAND` <a id="constant-COMMAND"></a> <a id="COMMAND-constant"></a>
Not documented.

### `DATABASE_NAME` <a id="constant-DATABASE_NAME"></a> <a id="DATABASE_NAME-constant"></a>
Not documented.

### `DEFAULT_OUTPUT` <a id="constant-DEFAULT_OUTPUT"></a> <a id="DEFAULT_OUTPUT-constant"></a>
Not documented.

### `ERD_FORMAT` <a id="constant-ERD_FORMAT"></a> <a id="ERD_FORMAT-constant"></a>
Not documented.

### `HAND_WRITTEN` <a id="constant-HAND_WRITTEN"></a> <a id="HAND_WRITTEN-constant"></a>
Pages left alone when stale pages are removed; written by hand

## Public Class Methods
### `active_record_config(config)` <a id="method-c-active_record_config"></a> <a id="active_record_config-class_method"></a>
ActiveRecord connection spec for a PG-style HTM config
- **`@param`** `config` [Hash] host, port, dbname, user, password, sslmode
- **`@return`** [Hash]

### `stale_files(dir, keep)` <a id="method-c-stale_files"></a> <a id="stale_files-class_method"></a>
Generated files in dir that the new run will not overwrite
- **`@param`** `dir` [String] Output directory
- **`@param`** `keep` [Array<String>] Basenames about to be written
- **`@return`** [Array<String>] Paths to delete

## Public Instance Methods
### `app(db)` <a id="method-i-app"></a> <a id="app-instance_method"></a>
The pgdd App for one database; HTM has no ActiveRecord models
- **`@param`** `db` [Pgdd::Database]
- **`@return`** [Pgdd::App]

### `call()` <a id="method-i-call"></a> <a id="call-instance_method"></a>
Reads the database and writes the documentation
- **`@return`** [Array<String>] Paths of the files written

### `initialize(config, output_dir: DEFAULT_OUTPUT, root: Dir.pwd)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `config` [Hash] PG-style connection config (HTM::Database.default_config)
- **`@param`** `output_dir` [String] Where the pages and diagrams are written
- **`@param`** `root` [String] Project root; migration links are relative to it
- **`@raise`** [ArgumentError]
- **`@return`** [DatabaseDocs] a new instance of DatabaseDocs
