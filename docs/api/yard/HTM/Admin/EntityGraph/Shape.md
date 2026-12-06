# Module HTM::Admin::EntityGraph::Shape <a id="module-HTM-Admin-EntityGraph-Shape"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/admin/entity_graph.rb |

The page's data from plain rows: no database, so each function can be tested
with rows written by hand

## Constants
### `MEMORY_BRANCH` <a id="constant-MEMORY_BRANCH"></a> <a id="MEMORY_BRANCH-constant"></a>
The branch (legend group) of the memories in an entity's graph

### `NOTES` <a id="constant-NOTES"></a> <a id="NOTES-constant"></a>
Closes the footer of an entity's graph and of the overview

### `PAGE` <a id="constant-PAGE"></a> <a id="PAGE-constant"></a>
What every entity graph tells the page in place of the tag graph's look and
wording

### `RADIUS` <a id="constant-RADIUS"></a> <a id="RADIUS-constant"></a>
Radius of the least and of the most mentioned entity

## Public Class Methods
### `aliased(entities, other_names)` <a id="method-c-aliased"></a> <a id="aliased-class_method"></a>
- **`@return`** [Array<Hash>] the entities, each with aliases: from +other_names+

### `entity_vertex(entity, count, radius)` <a id="method-c-entity_vertex"></a> <a id="entity_vertex-class_method"></a>
One entity as the page draws it
- **`@param`** `entity` [Hash] { id:, name:, type:, aliases: }, maybe description:
- **`@param`** `count` [Integer] memories mentioning it
- **`@param`** `radius` [Float]
- **`@return`** [Hash] { id:, h: heading, k: kind line, c: content, p: false, s: nil, b: type, t: names, tl:, r: }

### `entity_vertices(counted)` <a id="method-c-entity_vertices"></a> <a id="entity_vertices-class_method"></a>
The entities as the page draws them, sized by how many memories mention each
- **`@param`** `counted` [Hash{Hash => Integer}] entity ({ id:, name:, type:, aliases: }, maybe
description:) => memories mentioning it
- **`@return`** [Array<Hash>]

### `figures(entities, memories, edges)` <a id="method-c-figures"></a> <a id="figures-class_method"></a>
- **`@return`** [Array<Array>] the page's headline figures, [value, label] pairs, zeros left out

### `focus(rows)` <a id="method-c-focus"></a> <a id="focus-class_method"></a>
One entity's graph: the entity, its memories and the entities named with it, a
link per mention
- **`@param`** `rows` [Hash] see EntityGraph::Focus#rows
- **`@return`** [Hash] { meta:, branches:, sources:, nodes:, edges: } (see TagGraph.page_data)

### `focus_lede(entity, memories, others)` <a id="method-c-focus_lede"></a> <a id="focus_lede-class_method"></a>
- **`@return`** [String] the page's opening sentence for one entity's graph

### `key(id)` <a id="method-c-key"></a> <a id="key-class_method"></a>
- **`@return`** [String] how the page keys entity +id+, apart from the node ids

### `memory_vertex(row, rows, sources)` <a id="method-c-memory_vertex"></a> <a id="memory_vertex-class_method"></a>
One memory as the page draws it
- **`@param`** `row` [Hash] nodes row with :id, :content, :epistemic_status, :source_id, :occurred_at
- **`@param`** `rows` [Hash] EntityGraph::Focus#rows' rows (for :mentions and :parents)
- **`@param`** `sources` [Hash{Integer => Hash}] file_sources rows by id
- **`@return`** [Hash] { id:, k: kind line, c: content, p: proposition?, s: source id, b: "memory", t: entity names, tl: }

### `mention_edges(node_id, entities)` <a id="method-c-mention_edges"></a> <a id="mention_edges-class_method"></a>
- **`@return`** [Array<Array>] a [node id, entity key, 1.0] link from the node to each entity it mentions

### `overlaps(pairs, counts)` <a id="method-c-overlaps"></a> <a id="overlaps-class_method"></a>
- **`@param`** `pairs` [Array<Array>] [entity id, entity id, nodes mentioning both]
- **`@param`** `counts` [Hash{Integer => Integer}] nodes mentioning each entity
- **`@return`** [Array<Array>] [entity key, entity key, Jaccard overlap]: shared nodes over nodes mentioning either

### `overview(rows)` <a id="method-c-overview"></a> <a id="overview-class_method"></a>
The overview: the entities, two of them linked by the Jaccard overlap of the
memories mentioning them
- **`@param`** `rows` [Hash] see EntityGraph::Overview#rows
- **`@return`** [Hash] { meta:, branches:, sources:, nodes:, edges: } (see TagGraph.page_data)

### `radius(count, most)` <a id="method-c-radius"></a> <a id="radius-class_method"></a>
- **`@return`** [Float] an entity's radius: its share of the most mentions, by area

### `with_aliases(mentions, other_names)` <a id="method-c-with_aliases"></a> <a id="with_aliases-class_method"></a>
- **`@param`** `mentions` [Hash{Integer => Array<Hash>}] node id => [{ id:, name:, type: }]
- **`@param`** `other_names` [Hash{Integer => Array<String>}] entity id => its other names
- **`@return`** [Hash{Integer => Array<Hash>}] +mentions+, each entity with aliases:

### `written_summary(path, data)` <a id="method-c-written_summary"></a> <a id="written_summary-class_method"></a>
- **`@return`** [Array<String>] the lines reported once +data+ is written to +path+
