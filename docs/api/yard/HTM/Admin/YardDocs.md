# Module HTM::Admin::YardDocs <a id="module-HTM-Admin-YardDocs"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/admin/yard_docs.rb |

HTM's own YARD API reference (docs/api/yard), as Markdown for MkDocs: the
logic behind `asgard doc yard`, `doc fix_anchors` and `doc clean`

## Constants
### `DESCRIPTIONS` <a id="constant-DESCRIPTIONS"></a> <a id="DESCRIPTIONS-constant"></a>
Descriptions for the classes listed on the index page

### `INDEX_PAGE` <a id="constant-INDEX_PAGE"></a> <a id="INDEX_PAGE-constant"></a>
Not documented.

### `OUTPUT_DIR` <a id="constant-OUTPUT_DIR"></a> <a id="OUTPUT_DIR-constant"></a>
Not documented.

### `YARD_OPTIONS` <a id="constant-YARD_OPTIONS"></a> <a id="YARD_OPTIONS-constant"></a>
Not documented.

### `YARD_TAGS` <a id="constant-YARD_TAGS"></a> <a id="YARD_TAGS-constant"></a>
YARD tags escaped so pymdownx.magiclink does not link them as @mentions

## Public Class Methods
### `anchor_fixes()` <a id="method-c-anchor_fixes"></a> <a id="anchor_fixes-class_method"></a>
The heading-anchor rewrites fix_content applies, in order
- **`@return`** [Array<Array(Regexp, String)>] [pattern, gsub replacement]

### `build(output_dir: OUTPUT_DIR, index_path: INDEX_PAGE, out: $stdout, runner: method(:system))` <a id="method-c-build"></a> <a id="build-class_method"></a>
Run YARD into `output_dir`, then fix it up for MkDocs and write the index page
- **`@return`** [Hash, nil] fix_anchors' totals, nil when YARD failed

### `classes(output_dir = OUTPUT_DIR)` <a id="method-c-classes"></a> <a id="classes-class_method"></a>
Class pages YARD wrote under `output_dir`, as [name, description, link]
- **`@return`** [Array<Array(String, String, String)>]

### `clean(paths = [OUTPUT_DIR, ".yardoc", INDEX_PAGE], out: $stdout)` <a id="method-c-clean"></a> <a id="clean-class_method"></a>
Remove the generated YARD output
- **`@return`** [Array<String>] the paths removed

### `fix_anchors(output_dir = OUTPUT_DIR)` <a id="method-c-fix_anchors"></a> <a id="fix_anchors-class_method"></a>
Apply fix_content to every page under `output_dir`
- **`@return`** [Hash] { files:, anchors:, tags: } changed

### `fix_content(content)` <a id="method-c-fix_content"></a> <a id="fix_content-class_method"></a>
Rewrite YARD's Markdown for MkDocs: heading anchors become attribute lists
("## m() [](#a)" -> "## m() {: #a }") and **@tag** becomes **`@tag`**
- **`@param`** `content` [String] One YARD Markdown page
- **`@return`** [Array(String, Integer, Integer)] new content, anchors fixed, tags escaped

### `fix_notes(totals)` <a id="method-c-fix_notes"></a> <a id="fix_notes-class_method"></a>
- **`@return`** [Array<String>] build's report on what fix_anchors changed, when it changed anything

### `index_page(classes)` <a id="method-c-index_page"></a> <a id="index_page-class_method"></a>
- **`@return`** [String] the MkDocs page listing +classes+

### `yard_command(output_dir = OUTPUT_DIR)` <a id="method-c-yard_command"></a> <a id="yard_command-class_method"></a>
- **`@return`** [String] the `yard doc` command line writing into +output_dir+
