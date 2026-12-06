# Module HTM::Admin::TagGraph <a id="module-HTM-Admin-TagGraph"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/admin/tag_graph.rb |

`htm tags graph`: write an interactive force-directed graph of the nodes under
a tag prefix and the tag co-occurrence links between them (node_relationships,
written by GenerateRelationshipsJob) as one HTML file. The data and d3 are
embedded, so the file opens from disk.

Reading the database (graph_data) is kept apart from shaping the data (build,
branch_of, source_of, source_info) and writing the page (render), so each can
be tested on its own. The page itself (page_data, publish, render) also draws
`htm entities graph` (HTM::Admin::EntityGraph), which gives it other nodes and
labels.

**`@example`**
```ruby
HTM::Admin::TagGraph.write("medicine", path: "medicine.html")
```

## Constants
### `CONTENT_CHARS` <a id="constant-CONTENT_CHARS"></a> <a id="CONTENT_CHARS-constant"></a>
Not documented.

### `D3_URL` <a id="constant-D3_URL"></a> <a id="D3_URL-constant"></a>
Not documented.

### `DEFAULT_PATH` <a id="constant-DEFAULT_PATH"></a> <a id="DEFAULT_PATH-constant"></a>
Not documented.

### `FALLBACK_BRANCH` <a id="constant-FALLBACK_BRANCH"></a> <a id="FALLBACK_BRANCH-constant"></a>
Not documented.

### `TEMPLATE` <a id="constant-TEMPLATE"></a> <a id="TEMPLATE-constant"></a>
Not documented.

## Public Class Methods
### `branch_of(tags, prefix)` <a id="method-c-branch_of"></a> <a id="branch_of-class_method"></a>
The branch a node sits in: the level just below `prefix` (the root level when
nil) that most of its tags pass through
- **`@param`** `tags` [Array<String>]
- **`@param`** `prefix` [String, nil]
- **`@return`** [String] the branch, or "general" when no tag goes below +prefix+

**`@example`**
```ruby
branch_of(%w[medicine medicine:genetics medicine:genetics:gata1], "medicine") # => "genetics"
```

### `build(rows, prefix: nil)` <a id="method-c-build"></a> <a id="build-class_method"></a>
Shape the rows graph_data reads into the page's data
- **`@param`** `rows` [Hash] graph_data's rows:
- nodes [Array<Hash>] rows with :id, :content, :source_id
- tags [Hash{Integer => Array<String>}]
- edges [Array<Array>] [source_id, target_id, weight]
- parents [Hash{Integer => Hash}] see parent_rows
- sources [Array<Hash>] file_sources rows
- **`@param`** `prefix` [String, nil]
- **`@return`** [Hash] { meta:, branches:, sources:, nodes:, edges: }

### `database_name()` <a id="method-c-database_name"></a> <a id="database_name-class_method"></a>
- **`@return`** [String] the connected database's name

### `default_title(prefix)` <a id="method-c-default_title"></a> <a id="default_title-class_method"></a>
- **`@return`** [String] "HTM memory graph: medicine" or "HTM memory graph"

### `download_d3_library(out: $stdout)` <a id="method-c-download_d3_library"></a> <a id="download_d3_library-class_method"></a>
Download d3 so the page works offline
- **`@return`** [String, nil] the library source, nil when it cannot be fetched

### `graph_data(prefix)` <a id="method-c-graph_data"></a> <a id="graph_data-class_method"></a>
Read the nodes under `prefix`, their tags, their sources and the links between
them
- **`@return`** [Hash] { nodes:, tags:, edges:, sources:, parents: } as plain rows

### `graph_node(row, rows, source_rows, prefix)` <a id="method-c-graph_node"></a> <a id="graph_node-class_method"></a>
One node as the page draws it
- **`@param`** `row` [Hash] nodes row with :id, :content, :epistemic_status, :source_id
- **`@param`** `rows` [Hash] graph_data's rows (for :tags and :parents)
- **`@param`** `source_rows` [Hash{Integer => Hash}] file_sources rows by id
- **`@param`** `prefix` [String, nil]
- **`@return`** [Hash] { id:, c: content, p: proposition?, s: source id, b: branch, t: tags }

### `lineage(rows)` <a id="method-c-lineage"></a> <a id="lineage-class_method"></a>
- **`@param`** `rows` [Array<Hash>] node rows with :id, :source_id
- **`@return`** [Hash{Integer => Hash}] id => { source_id:, parent: } for each row

### `missing_parents(links, known)` <a id="method-c-missing_parents"></a> <a id="missing_parents-class_method"></a>
- **`@param`** `links` [Array<Hash>] { source_id:, parent: } values of lineage
- **`@param`** `known` [Hash{Integer => Hash}] the lineage read so far
- **`@return`** [Array<Integer>] the parents +links+ name that +known+ lacks

### `node_tags(ids)` <a id="method-c-node_tags"></a> <a id="node_tags-class_method"></a>
- **`@return`** [Hash{Integer => Array<String>}] live tag names per node id

### `page_data(graph_nodes, edges, source_rows, **meta)` <a id="method-c-page_data"></a> <a id="page_data-class_method"></a>
The data a graph page draws
- **`@param`** `graph_nodes` [Array<Hash>] the nodes as the page draws them (see graph_node)
- **`@param`** `edges` [Array<Array>] [node id, node id, weight]
- **`@param`** `source_rows` [Hash{Integer => Hash}] file_sources rows by id
- **`@param`** `meta` [Hash] what the page is told about itself: prefix: for the tag graph; a graph of
something else replaces the tag graph's look and wording with theme:, note:, lede:, figs:,
slider: and labels: (see the template's opening comment)
- **`@return`** [Hash] { meta:, branches:, sources:, nodes:, edges: }

### `parent_rows(nodes, max_depth: 5)` <a id="method-c-parent_rows"></a> <a id="parent_rows-class_method"></a>
The source_id and parent of each node a proposition descends from that is not
itself in the graph, so propositions find their file
- **`@param`** `nodes` [Array<Hash>] rows with :id, :source_id
- **`@param`** `max_depth` [Integer] generations followed; proposition chains
are one level deep, so the cap only guards against cycles
- **`@return`** [Hash{Integer => Hash}] id => { source_id:, parent: }

### `proposition?(row)` <a id="method-c-proposition-3F"></a> <a id="proposition?-class_method"></a>
- **`@return`** [Boolean] whether a nodes row is a proposition (extracted, not a file chunk)

### `publish(data, path:, out: $stdout, d3_js: :fetch, **page)` <a id="method-c-publish"></a> <a id="publish-class_method"></a>
Write `data` (see page_data) as a graph page of the connected database
- **`@param`** `data` [Hash] { meta:, branches:, sources:, nodes:, edges: }
- **`@param`** `path` [String] Output file
- **`@param`** `out` [IO]
- **`@param`** `d3_js` [String, nil, Symbol] as for write
- **`@param`** `page` [Hash] title: for render
- **`@raise`** [HTM::Admin::Error] when +path+ cannot be written (checked before d3 is downloaded)
- **`@return`** [String] the path written

### `ranked(values)` <a id="method-c-ranked"></a> <a id="ranked-class_method"></a>
- **`@return`** [Array<String>] the distinct values, most frequent first (ties by name)

### `render(data, title:, database:, d3_js: nil, generated: Time.now)` <a id="method-c-render"></a> <a id="render-class_method"></a>
Fill the page template
- **`@param`** `data` [Hash] from build
- **`@param`** `title` [String]
- **`@param`** `database` [String]
- **`@param`** `d3_js` [String, nil] d3 source to embed; nil links the CDN copy
- **`@param`** `generated` [Time]
- **`@return`** [String] the HTML page

### `source_info(row)` <a id="method-c-source_info"></a> <a id="source_info-class_method"></a>
How the page names and links a file source, from its frontmatter
- **`@param`** `row` [Hash] file_sources row with :id, :file_path, :frontmatter
- **`@return`** [Hash] { id:, title:, url:, detail: }

### `source_key(id, parents, source_rows)` <a id="method-c-source_key"></a> <a id="source_key-class_method"></a>
- **`@return`** [String, nil] the id of the file node +id+ came from, as the page keys its sources

### `source_node_ids(ids)` <a id="method-c-source_node_ids"></a> <a id="source_node_ids-class_method"></a>
- **`@param`** `ids` [Array<Integer>] node ids
- **`@return`** [Hash{Integer => Integer}] node id => the node it was derived from

### `source_of(id, parents)` <a id="method-c-source_of"></a> <a id="source_of-class_method"></a>
The file a node came from: its own source, or the source of the node it was
extracted from (propositions)
- **`@param`** `id` [Integer]
- **`@param`** `parents` [Hash{Integer => Hash}] id => { source_id:, parent: }
- **`@return`** [Integer, nil] file_sources id

### `tag_scope(prefix)` <a id="method-c-tag_scope"></a> <a id="tag_scope-class_method"></a>
- **`@return`** [Sequel::Dataset] live tags named +prefix+ or under it (all live tags when nil)

### `writable!(path)` <a id="method-c-writable-21"></a> <a id="writable!-class_method"></a>
- **`@raise`** [SystemCallError] when +path+'s directory is missing, or the file (its directory, for a new file) is read-only

### `write(prefix = nil, path: DEFAULT_PATH, title: nil, d3_js: :fetch, out: $stdout)` <a id="method-c-write"></a> <a id="write-class_method"></a>
Write the graph page for the nodes under `prefix` (every tagged node when nil)
- **`@param`** `prefix` [String, nil] Tag prefix, e.g. "medicine"
- **`@param`** `path` [String] Output file
- **`@param`** `title` [String, nil] Page title; defaults to one naming the prefix
- **`@param`** `d3_js` [String, nil, Symbol] d3 source to embed; :fetch downloads it,
nil links the CDN copy instead (the page then needs a connection)
- **`@param`** `out` [IO]
- **`@return`** [String, nil] the path written, nil when no node matched

### `writing(path)` <a id="method-c-writing"></a> <a id="writing-class_method"></a>
Runs the block, which writes `path`
- **`@raise`** [HTM::Admin::Error] naming the path and the reason, when the system refuses

### `written_summary(path, data)` <a id="method-c-written_summary"></a> <a id="written_summary-class_method"></a>
- **`@return`** [Array<String>] the lines write reports once +data+ is written to +path+
