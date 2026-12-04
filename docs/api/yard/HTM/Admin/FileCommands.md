# Module HTM::Admin::FileCommands <a id="module-HTM-Admin-FileCommands"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/admin/file_commands.rb |

The `asgard files ...` commands: load markdown files into long-term memory and
keep them in sync

The module functions are the task entry points and the helpers that print
nothing; Console runs the commands against a given terminal and memory.

## Constants
### `CHUNK_TOTALS` <a id="constant-CHUNK_TOTALS"></a> <a id="CHUNK_TOTALS-constant"></a>
Chunk counts load_totals reports, by the HTM#load_file result key they sum

### `INFO_NOTES` <a id="constant-INFO_NOTES"></a> <a id="INFO_NOTES-constant"></a>
info's "Needs sync" value per sync_state

### `LIST_NOTES` <a id="constant-LIST_NOTES"></a> <a id="LIST_NOTES-constant"></a>
list's note per sync_state

### `ROBOT_NAME` <a id="constant-ROBOT_NAME"></a> <a id="ROBOT_NAME-constant"></a>
Not documented.

## Public Class Methods
### `chunk_summary(result)` <a id="method-c-chunk_summary"></a> <a id="chunk_summary-class_method"></a>
- **`@return`** [String] "created, updated, deleted" counts of one load result

### `file_totals()` <a id="method-c-file_totals"></a> <a id="file_totals-class_method"></a>
- **`@return`** [Hash] { files:, chunks:, needs_sync:, missing: } over every loaded file

### `find_source(path)` <a id="method-c-find_source"></a> <a id="find_source-class_method"></a>
- **`@return`** [HTM::Models::FileSource, nil] the source loaded from +path+, as given or expanded

### `htm()` <a id="method-c-htm"></a> <a id="htm-class_method"></a>
- **`@return`** [HTM] the robot the files are loaded as

### `info(path)` <a id="method-c-info"></a> <a id="info-class_method"></a>
Print the details of one loaded file (see Console#info)

### `list()` <a id="method-c-list"></a> <a id="list-class_method"></a>
Print every loaded file source (see Console#list)

### `load(path, force: nil)` <a id="method-c-load"></a> <a id="load-class_method"></a>
Load one markdown file (see Console#load)

### `load_counts(result)` <a id="method-c-load_counts"></a> <a id="load_counts-class_method"></a>
- **`@return`** [Hash{String => Object}] the counts of one HTM#load_file result, by label

### `load_dir(path, pattern: '**/*.md', force: nil)` <a id="method-c-load_dir"></a> <a id="load_dir-class_method"></a>
Load every file matching `pattern` under `path` (see Console#load_dir)

### `load_totals(results)` <a id="method-c-load_totals"></a> <a id="load_totals-class_method"></a>
Totals over HTM#load_directory's results
- **`@return`** [Hash] { files:, skipped:, created:, updated:, deleted: }

### `preview(content)` <a id="method-c-preview"></a> <a id="preview-class_method"></a>
- **`@return`** [String] the first 60 characters of +content+ on one line

### `source_details(source)` <a id="method-c-source_details"></a> <a id="source_details-class_method"></a>
- **`@return`** [Hash{String => Object}] info's details of +source+, by label

### `source_lines(source)` <a id="method-c-source_lines"></a> <a id="source_lines-class_method"></a>
- **`@return`** [Array<String>] list's two lines for +source+

### `stat_notes(totals)` <a id="method-c-stat_notes"></a> <a id="stat_notes-class_method"></a>
- **`@return`** [Array<String>] stats' lines on missing files and chunks per file, when they apply

### `stats()` <a id="method-c-stats"></a> <a id="stats-class_method"></a>
Print totals over every loaded file (see Console#stats)

### `sum_of(results, key)` <a id="method-c-sum_of"></a> <a id="sum_of-class_method"></a>
- **`@return`** [Integer] the sum of +key+ over +results+

### `sync()` <a id="method-c-sync"></a> <a id="sync-class_method"></a>
Reload every loaded file that changed on disk (see Console#sync)

### `sync_state(source)` <a id="method-c-sync_state"></a> <a id="sync_state-class_method"></a>
- **`@return`** [Symbol] :missing, :needs_sync or :synced for a file source

### `unload(path)` <a id="method-c-unload"></a> <a id="unload-class_method"></a>
Soft delete the chunks loaded from `path` (see Console#unload)
