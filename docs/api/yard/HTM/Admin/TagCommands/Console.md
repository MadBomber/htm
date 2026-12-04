# Class HTM::Admin::TagCommands::Console <a id="class-HTM-Admin-TagCommands-Console"></a>

|  |  |
| --- | --- |
| **Inherits** | Admin::Console |
| **Defined in** | lib/htm/admin/tag_commands.rb |

The `asgard tags ...` commands, reporting to `out`

**`@example`**
```ruby
HTM::Admin::TagCommands::Console.new(out: StringIO.new).tree("ai")
```

## Constants
### `RESTORE_STEPS` <a id="constant-RESTORE_STEPS"></a> <a id="RESTORE_STEPS-constant"></a>
restore_plurals' step by its apply: flag; anything else lists the repairs only

## Public Instance Methods
### `cleanup(now: Time.now)` <a id="method-i-cleanup"></a> <a id="cleanup-instance_method"></a>
Soft delete stale node_tags rows and orphaned tags, after confirmation
- **`@return`** [Hash, nil] { node_tags:, tags: } soft-deleted, nil when nothing was done

### `export(prefix = nil, dir: '.')` <a id="method-i-export"></a> <a id="export-instance_method"></a>
Write tags.txt, tags.md and tags.svg into `dir`
- **`@return`** [Array<String>, nil] the files written

### `mermaid(prefix = nil, path: 'tags.md')` <a id="method-i-mermaid"></a> <a id="mermaid-instance_method"></a>
Write the tags as a Mermaid flowchart to `path`

### `rebuild()` <a id="method-i-rebuild"></a> <a id="rebuild-instance_method"></a>
Delete every tag and extract them again for every node, after confirmation
- **`@return`** [Hash, nil] { ok:, failed: }, nil when aborted

### `restore_plurals(prefix = nil, apply: nil)` <a id="method-i-restore_plurals"></a> <a id="restore_plurals-instance_method"></a>
List the tags the old normalizer mangled; with `apply`, rename each (subtree
included) to its restored name, merging into it if it already exists. Renames
are soft deletes plus relinks, as merge_tags.
- **`@param`** `prefix` [String, nil] only tags under this prefix
- **`@param`** `apply` [Boolean, nil] rename the tags instead of only listing them
- **`@return`** [Array<Array(String, String)>] the repairs found

### `svg(prefix = nil, path: 'tags.svg')` <a id="method-i-svg"></a> <a id="svg-instance_method"></a>
Write the tags as an SVG diagram to `path`

### `tree(prefix = nil)` <a id="method-i-tree"></a> <a id="tree-instance_method"></a>
Print the tag tree
- **`@return`** [Integer, nil] tags printed, nil when there are none
