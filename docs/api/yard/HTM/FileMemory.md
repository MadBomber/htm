# Module HTM::FileMemory <a id="module-HTM-FileMemory"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/file_memory.rb |

HTM's file API: loads text files into long-term memory as chunked nodes, lists
the nodes loaded from a file, and unloads them. Mixed into HTM; relies on the
host's @long_term_memory, @working_memory and #update_robot_activity.

## Public Instance Methods
### `load_directory(path, pattern: '**/*.md', force: false)` <a id="method-i-load_directory"></a> <a id="load_directory-instance_method"></a>
Load all matching files from a directory into long-term memory
- **`@param`** `path` [String] Directory path
- **`@param`** `pattern` [String] Glob pattern
- **`@param`** `force` [Boolean] Force re-sync even if unchanged
- **`@return`** [Array<Hash>] Results for each file

**@example Load all markdown files recursively**
```ruby
results = htm.load_directory('/path/to/docs')
```

**@example Load only top-level markdown files**
```ruby
results = htm.load_directory('/path/to/docs', pattern: '*.md')
```

### `load_file(path, force: false)` <a id="method-i-load_file"></a> <a id="load_file-instance_method"></a>
Load a single file into long-term memory

Reads a text-based file (starting with markdown), chunks it by paragraph, and
stores each chunk as a node. YAML frontmatter is parsed and stored on the file
source (HTM::Models::FileSource#frontmatter), not in chunk text.
- **`@param`** `path` [String] Path to file
- **`@param`** `force` [Boolean] Force re-sync even if mtime unchanged
- **`@return`** [Hash] Result with keys:
- :file_path [String] Absolute path to file
- :chunks_created [Integer] Number of new chunks created
- :chunks_updated [Integer] Number of existing chunks updated
- :chunks_deleted [Integer] Number of chunks soft-deleted
- :skipped [Boolean] True if file was unchanged and skipped

**@example Load a markdown file**
```ruby
result = htm.load_file('/path/to/doc.md')
# => { file_path: '/path/to/doc.md', chunks_created: 5, ... }
```

**@example Force re-sync even if unchanged**
```ruby
result = htm.load_file('/path/to/doc.md', force: true)
```

### `nodes_from_file(file_path)` <a id="method-i-nodes_from_file"></a> <a id="nodes_from_file-instance_method"></a>
Get all nodes loaded from a specific file
- **`@param`** `file_path` [String] Path to the source file
- **`@return`** [Array<HTM::Models::Node>] Nodes from this file, ordered by chunk_position

**`@example`**
```ruby
nodes = htm.nodes_from_file('/path/to/doc.md')
nodes.each { |node| puts node.content }
```

### `unload_file(file_path)` <a id="method-i-unload_file"></a> <a id="unload_file-instance_method"></a>
Unload a file (soft-delete all its chunks and remove source record in one
transaction)
- **`@param`** `file_path` [String] Path to the source file
- **`@return`** [Integer] Number of nodes soft-deleted

**`@example`**
```ruby
count = htm.unload_file('/path/to/doc.md')
puts "Unloaded #{count} chunks"
```
