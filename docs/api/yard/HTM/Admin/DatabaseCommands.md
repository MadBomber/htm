# Module HTM::Admin::DatabaseCommands <a id="module-HTM-Admin-DatabaseCommands"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/admin/database_commands.rb |

The `htm db ...` commands that are more than one HTM::Database call

## Constants
### `DROP_PROMPT` <a id="constant-DROP_PROMPT"></a> <a id="DROP_PROMPT-constant"></a>
Not documented.

### `ORPHANED_ROWS` <a id="constant-ORPHANED_ROWS"></a> <a id="ORPHANED_ROWS-constant"></a>
Labels, purge_counts keys and notes of the orphaned rows purge_all reports

### `SOFT_DELETED_ROWS` <a id="constant-SOFT_DELETED_ROWS"></a> <a id="SOFT_DELETED_ROWS-constant"></a>
Labels, purge_counts keys and notes of the soft-deleted rows purge_all reports

## Public Class Methods
### `console_command(config = HTM::SequelConfig.load_database_config)` <a id="method-c-console_command"></a> <a id="console_command-class_method"></a>
- **`@return`** [Array<String>] the psql command line for the configured database

### `count_line(label, count, width, gap: 2)` <a id="method-c-count_line"></a> <a id="count_line-class_method"></a>
- **`@return`** [String] +label+ padded to +width+ and +count+ right-aligned in 8 columns

### `create(config = HTM::SequelConfig.load_database_config, out: $stdout)` <a id="method-c-create"></a> <a id="create-class_method"></a>
Create the configured database (with pgvector and pg_trgm) unless it exists
- **`@raise`** [HTM::Admin::Error] when PostgreSQL refuses
- **`@return`** [Symbol] :created or :exists

### `create_database(config)` <a id="method-c-create_database"></a> <a id="create_database-class_method"></a>
Create the configured database unless the server already has it
- **`@param`** `config` [Hash] HTM::SequelConfig.load_database_config
- **`@return`** [Boolean] true when created, false when it already existed

### `database_exists?(conn, name)` <a id="method-c-database_exists-3F"></a> <a id="database_exists?-class_method"></a>
- **`@return`** [Boolean] whether the server behind +conn+ has database +name+

### `drop(confirm: nil)` <a id="method-c-drop"></a> <a id="drop-class_method"></a>
Drop all HTM tables, asking first unless `confirm`
- **`@return`** [Symbol, nil] :dropped, nil when cancelled

### `enable_extensions(config, extensions: %w[vector pg_trgm]))` <a id="method-c-enable_extensions"></a> <a id="enable_extensions-class_method"></a>
Enable the extensions HTM needs in the configured database

### `entity_table_counts(counts)` <a id="method-c-entity_table_counts"></a> <a id="entity_table_counts-class_method"></a>
- **`@param`** `counts` [Hash] EntityCommands.counts
- **`@return`** [Array<Array(String, Integer, String)>] [table, count, note] for the entity tables

### `extract_all_propositions(sources, robot, out)` <a id="method-c-extract_all_propositions"></a> <a id="extract_all_propositions-class_method"></a>
Extract propositions for every node of `sources` under a progress bar
- **`@return`** [Hash] { ok:, failed:, created: }

### `orphaned_links(model)` <a id="method-c-orphaned_links"></a> <a id="orphaned_links-class_method"></a>
- **`@return`** [Sequel::Dataset] rows of +model+ (node_tags, robot_nodes) pointing to missing nodes

### `orphaned_propositions()` <a id="method-c-orphaned_propositions"></a> <a id="orphaned_propositions-class_method"></a>
Proposition nodes (active or soft-deleted) with no derived_from link: their
source node was purged, which cascades away the link
- **`@return`** [Sequel::Dataset]

### `orphaned_robots()` <a id="method-c-orphaned_robots"></a> <a id="orphaned_robots-class_method"></a>
- **`@return`** [Sequel::Dataset] robots with no memory nodes

### `pg_connect(config, dbname: config[:database])` <a id="method-c-pg_connect"></a> <a id="pg_connect-class_method"></a>
Open a PG connection from an HTM database config
- **`@param`** `config` [Hash] HTM::SequelConfig.load_database_config
- **`@param`** `dbname` [String] Database to connect to
- **`@return`** [PG::Connection]

### `pgvector_version(conn)` <a id="method-c-pgvector_version"></a> <a id="pgvector_version-class_method"></a>
- **`@return`** [String, nil] the installed pgvector version, nil when absent

### `print_purge_counts(counts, out)` <a id="method-c-print_purge_counts"></a> <a id="print_purge_counts-class_method"></a>
Not documented.

### `print_purge_rows(specs, counts, out)` <a id="method-c-print_purge_rows"></a> <a id="print_purge_rows-class_method"></a>
Print one line per [label, key, note] of `specs` with its count from `counts`

### `print_purged(purged, out)` <a id="method-c-print_purged"></a> <a id="print_purged-class_method"></a>
Not documented.

### `print_ranking(title, rows, out)` <a id="method-c-print_ranking"></a> <a id="print_ranking-class_method"></a>
Not documented.

### `print_table_counts(rows, out)` <a id="method-c-print_table_counts"></a> <a id="print_table_counts-class_method"></a>
Not documented.

### `purge!()` <a id="method-c-purge-21"></a> <a id="purge!-class_method"></a>
Permanently delete soft-deleted and orphaned records, children first
- **`@return`** [Hash{Symbol => Integer}] rows deleted per kind

### `purge_all()` <a id="method-c-purge_all"></a> <a id="purge_all-class_method"></a>
Report what would be purged, ask, then purge (see Console#purge_all)

### `purge_counts()` <a id="method-c-purge_counts"></a> <a id="purge_counts-class_method"></a>
What purge_all would delete
- **`@return`** [Hash{Symbol => Integer}]

### `rebuild_embeddings()` <a id="method-c-rebuild_embeddings"></a> <a id="rebuild_embeddings-class_method"></a>
Clear every embedding and regenerate them all, after confirmation (see
Console#rebuild_embeddings)

### `rebuild_propositions()` <a id="method-c-rebuild_propositions"></a> <a id="rebuild_propositions-class_method"></a>
Delete every proposition node and extract them all again, after confirmation
(see Console#rebuild_propositions)

### `reset(confirm: nil)` <a id="method-c-reset"></a> <a id="reset-class_method"></a>
Drop all HTM tables and set the schema up again, asking first unless `confirm`
- **`@return`** [Symbol, nil] :reset, nil when cancelled

### `robot_label(id)` <a id="method-c-robot_label"></a> <a id="robot_label-class_method"></a>
- **`@return`** [String] the name of robot +id+, or "Unknown (id)" when it is gone

### `stats(out: $stdout)` <a id="method-c-stats"></a> <a id="stats-class_method"></a>
Print record counts for every HTM table, top robots, top root tags and
entities by type

### `table_counts()` <a id="method-c-table_counts"></a> <a id="table_counts-class_method"></a>
Row counts per HTM table, with a note for nodes
- **`@return`** [Array<Array(String, Integer, String)>] [table, count, note]

### `top_robots(limit = 5)` <a id="method-c-top_robots"></a> <a id="top_robots-class_method"></a>
- **`@return`** [Array<Array(String, Integer)>] robots with the most active nodes

### `top_root_tags(limit = 5)` <a id="method-c-top_root_tags"></a> <a id="top_root_tags-class_method"></a>
- **`@return`** [Array<Array(String, Integer)>] root tag names with the most tags under them

### `verify(config = HTM::SequelConfig.load_database_config, out: $stdout)` <a id="method-c-verify"></a> <a id="verify-class_method"></a>
Connect to the configured database and report pgvector
- **`@raise`** [HTM::Admin::Error] when the connection fails
- **`@return`** [true]
