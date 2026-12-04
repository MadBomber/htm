# Class HTM::Admin::FileCommands::Console <a id="class-HTM-Admin-FileCommands-Console"></a>

|  |  |
| --- | --- |
| **Inherits** | Admin::Console |
| **Defined in** | lib/htm/admin/file_commands.rb |

The `asgard files ...` commands, reporting to `out` and loading through
`memory` (an HTM; the FileLoader robot when nil)

**`@example`**
```ruby
HTM::Admin::FileCommands::Console.new(out: StringIO.new, memory: htm).load("docs/guide.md")
```

## Public Instance Methods
### `info(path)` <a id="method-i-info"></a> <a id="info-instance_method"></a>
Print the details of one loaded file
- **`@raise`** [HTM::Admin::Error] when +path+ was never loaded
- **`@return`** [HTM::Models::FileSource]

### `initialize(memory: nil)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `memory` [HTM, nil]
- **`@return`** [Console] a new instance of Console

### `list()` <a id="method-i-list"></a> <a id="list-instance_method"></a>
Print every loaded file source
- **`@return`** [Integer] how many there are

### `load(path, force: nil)` <a id="method-i-load"></a> <a id="load-instance_method"></a>
Load one markdown file
- **`@raise`** [HTM::Admin::Error] when +path+ is not a file
- **`@return`** [Hash] HTM#load_file's result

### `load_dir(path, pattern: '**/*.md', force: nil)` <a id="method-i-load_dir"></a> <a id="load_dir-instance_method"></a>
Load every file matching `pattern` under `path`
- **`@raise`** [HTM::Admin::Error] when +path+ is not a directory
- **`@return`** [Array<Hash>] HTM#load_directory's results

### `stats()` <a id="method-i-stats"></a> <a id="stats-instance_method"></a>
Print totals over every loaded file
- **`@return`** [Hash] { files:, chunks:, needs_sync:, missing: }

### `sync()` <a id="method-i-sync"></a> <a id="sync-instance_method"></a>
Reload every loaded file that changed on disk
- **`@return`** [Hash] { synced:, skipped:, missing: }

### `unload(path)` <a id="method-i-unload"></a> <a id="unload-instance_method"></a>
Soft delete the chunks loaded from `path`
- **`@return`** [Integer] chunks unloaded (0 when +path+ was never loaded)
