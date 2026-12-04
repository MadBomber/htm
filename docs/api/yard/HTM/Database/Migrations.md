# Module HTM::Database::Migrations <a id="module-HTM-Database-Migrations"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/database.rb |

The Sequel migrations in db/migrate/ and the schema_migrations table that
records which have run

## Constants
### `DIR` <a id="constant-DIR"></a> <a id="DIR-constant"></a>
Not documented.

## Public Class Methods
### `applied_versions()` <a id="method-c-applied_versions"></a> <a id="applied_versions-class_method"></a>
- **`@return`** [Array<Integer>] versions recorded in schema_migrations ([] before it exists)

### `available()` <a id="method-c-available"></a> <a id="available-class_method"></a>
- **`@return`** [Array<Hash>] { version:, name: } of every migration file, by version

### `ensure_table(db)` <a id="method-c-ensure_table"></a> <a id="ensure_table-class_method"></a>
Create schema_migrations unless it exists

### `print_status(available, applied)` <a id="method-c-print_status"></a> <a id="print_status-class_method"></a>
Print each available migration, marked when applied, and a summary

### `run_all()` <a id="method-c-run_all"></a> <a id="run_all-class_method"></a>
Run every migration in DIR not yet recorded in schema_migrations
- **`@return`** [void]

### `run_file(file, db)` <a id="method-c-run_file"></a> <a id="run_file-class_method"></a>
Run one migration file unless schema_migrations records it
