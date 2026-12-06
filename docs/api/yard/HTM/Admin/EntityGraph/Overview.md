# Class HTM::Admin::EntityGraph::Overview <a id="class-HTM-Admin-EntityGraph-Overview"></a>

|  |  |
| --- | --- |
| **Inherits** | EntityGraph |
| **Defined in** | lib/htm/admin/entity_graph.rb |

The most mentioned entities, two of them linked when one memory mentions both

## Constants
### `LIMIT` <a id="constant-LIMIT"></a> <a id="LIMIT-constant"></a>
Entities shown unless a limit is given

### `PAIRS_SQL` <a id="constant-PAIRS_SQL"></a> <a id="PAIRS_SQL-constant"></a>
Pairs of the given entities (each with everything merged into it) that active
nodes mention together, with the number of such nodes

## Public Instance Methods
### `data()` <a id="method-i-data"></a> <a id="data-instance_method"></a>
- **`@return`** [Hash] the page's data: { meta:, branches:, sources:, nodes:, edges: }

### `default_title()` <a id="method-i-default_title"></a> <a id="default_title-instance_method"></a>
- **`@return`** [String] the page's title

### `initialize(type: nil, limit: nil)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `type` [String, nil] only entities of this type
- **`@param`** `limit` [Integer, nil] entities at most, most mentioned first
- **`@return`** [Overview] a new instance of Overview

### `nothing_to_draw()` <a id="method-i-nothing_to_draw"></a> <a id="nothing_to_draw-instance_method"></a>
- **`@return`** [String] why there is no page to write

### `rows()` <a id="method-i-rows"></a> <a id="rows-instance_method"></a>
Read the most mentioned entities and how often each two are mentioned together
- **`@return`** [Hash] { entities:, pairs: } with entity summaries (HTM::EntityMemory::Facts.summary)
and [entity id, entity id, nodes mentioning both] pairs
