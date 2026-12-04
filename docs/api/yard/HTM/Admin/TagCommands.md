# Module HTM::Admin::TagCommands <a id="module-HTM-Admin-TagCommands"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/admin/tag_commands.rb |

The `asgard tags ...` commands: show, export, rebuild, clean up and repair the
tag hierarchy

The module functions are the task entry points and the helpers that print
nothing; Console runs the commands against a given terminal.

## Constants
### `KEEP_SINGULAR` <a id="constant-KEEP_SINGULAR"></a> <a id="KEEP_SINGULAR-constant"></a>
Singular forms the skip-list rule must not pluralize back: each is a word of
its own (async-http is not a mangled async-https)

## Public Class Methods
### `cleanup()` <a id="method-c-cleanup"></a> <a id="cleanup-class_method"></a>
Soft delete stale node_tags rows and orphaned tags, after confirmation (see
Console#cleanup)

### `clear_tags()` <a id="method-c-clear_tags"></a> <a id="clear_tags-class_method"></a>
Delete every node-tag association and every tag
- **`@return`** [Array(Integer, Integer)] node_tags and tags rows deleted

### `export(prefix = nil)` <a id="method-c-export"></a> <a id="export-class_method"></a>
Write tags.txt, tags.md and tags.svg (see Console#export)

### `export_files(tags, prefix, count)` <a id="method-c-export_files"></a> <a id="export_files-class_method"></a>
The files export writes
- **`@return`** [Hash{String => Array(String, String)}] file name => [content, label]

### `mermaid(prefix = nil)` <a id="method-c-mermaid"></a> <a id="mermaid-class_method"></a>
Write the tags as a Mermaid flowchart to tags.md (see Console#mermaid)

### `plural_repairs(prefix = nil)` <a id="method-c-plural_repairs"></a> <a id="plural_repairs-class_method"></a>
Every active tag whose name the old normalizer mangled, shortest first so a
parent is renamed (taking its subtree) before its children
- **`@param`** `prefix` [String, nil] only tags under this prefix
- **`@return`** [Array<Array(String, String)>] [old name, restored name] pairs

### `prefix_note(prefix)` <a id="method-c-prefix_note"></a> <a id="prefix_note-class_method"></a>
- **`@return`** [String] " (prefix: x)" or ""

### `rebuild()` <a id="method-c-rebuild"></a> <a id="rebuild-class_method"></a>
Delete every tag and extract them again for every node, after confirmation
(see Console#rebuild)

### `rebuild_plan(node_count)` <a id="method-c-rebuild_plan"></a> <a id="rebuild_plan-class_method"></a>
What rebuild will do, for the confirmation prompt
- **`@return`** [Array<String>]

### `restore_plural(from, into)` <a id="method-c-restore_plural"></a> <a id="restore_plural-class_method"></a>
Rename tag `from` (subtree included) to `into`, merging into it if it already
exists. A rename is a soft delete plus relinks, as merge_tags.
- **`@return`** [Boolean] whether +from+ was renamed; false when it is gone
(moved already with its parent)

### `restore_plurals(prefix = nil, apply: nil)` <a id="method-c-restore_plurals"></a> <a id="restore_plurals-class_method"></a>
List, or with `apply` rename, the tags the old normalizer mangled (see
Console#restore_plurals)

### `restored_plural_level(level, keep)` <a id="method-c-restored_plural_level"></a> <a id="restored_plural_level-class_method"></a>
- **`@return`** [String] +level+ with its "s" back, or +level+ unchanged

### `restored_plural_name(name, contents)` <a id="method-c-restored_plural_name"></a> <a id="restored_plural_name-class_method"></a>
The name `name` had before the old normalizer trimmed a trailing "s" from a
level that is a name or a fixed plural. A level is restored when its plural
is:
*   a name the tag's own nodes spell as one (AlchemyCMS, state_machines)
*   something with an ending no plural has (cms, js, aas)
*   a skip-list word as the last part of a hyphenated level (ruby-on-rails,
    civil-rights), or an OS or *ops name (chromeos, mlops)
- **`@param`** `name` [String] tag name
- **`@param`** `contents` [Array<String>] content of the nodes carrying the tag
- **`@return`** [String] the restored name, or +name+ when nothing was trimmed

### `scope(prefix = nil)` <a id="method-c-scope"></a> <a id="scope-class_method"></a>
- **`@return`** [Sequel::Dataset] tags under +prefix+, or every tag when nil

### `skip_list_plural?(level)` <a id="method-c-skip_list_plural-3F"></a> <a id="skip_list_plural?-class_method"></a>
- **`@return`** [Boolean] whether +level+ is a skip-list word with its "s" trimmed

### `soft_delete_all(targets, counts, now)` <a id="method-c-soft_delete_all"></a> <a id="soft_delete_all-class_method"></a>
Soft delete the rows of each dataset of `targets` that `counts` says has any
- **`@param`** `targets` [Hash{Symbol => Sequel::Dataset}]
- **`@param`** `counts` [Hash{Symbol => Integer}] rows per target
- **`@param`** `now` [Time] the deleted_at stamp
- **`@return`** [Hash{Symbol => Integer}] rows soft-deleted per target

### `stale_node_tags()` <a id="method-c-stale_node_tags"></a> <a id="stale_node_tags-class_method"></a>
- **`@return`** [Sequel::Dataset] active node_tags rows whose node is soft-deleted or missing

### `svg(prefix = nil)` <a id="method-c-svg"></a> <a id="svg-class_method"></a>
Write the tags as an SVG diagram to tags.svg (see Console#svg)

### `title(prefix)` <a id="method-c-title"></a> <a id="title-class_method"></a>
- **`@return`** [String] the title for an SVG of +prefix+'s tags

### `tree(prefix = nil)` <a id="method-c-tree"></a> <a id="tree-class_method"></a>
Print the tag tree (see Console#tree)

### `tree_text(tags, prefix, count)` <a id="method-c-tree_text"></a> <a id="tree_text-class_method"></a>
- **`@return`** [String] the tag tree as text, with a heading and a total
