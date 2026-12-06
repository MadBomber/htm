# Class HTM::Admin::EntityGraph::Focus <a id="class-HTM-Admin-EntityGraph-Focus"></a>

|  |  |
| --- | --- |
| **Inherits** | EntityGraph |
| **Defined in** | lib/htm/admin/entity_graph.rb |

One entity with the memories that mention it and the entities those memories
also mention

## Constants
### `LIMIT` <a id="constant-LIMIT"></a> <a id="LIMIT-constant"></a>
Memories shown unless a limit is given

## Public Instance Methods
### `data()` <a id="method-i-data"></a> <a id="data-instance_method"></a>
- **`@return`** [Hash] the page's data: { meta:, branches:, sources:, nodes:, edges: }

### `default_title()` <a id="method-i-default_title"></a> <a id="default_title-instance_method"></a>
- **`@return`** [String] "HTM entity graph: Globex"

### `initialize(name, type: nil, limit: nil)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `name` [String] the entity's name, alias or id
- **`@param`** `type` [String, nil] its type, when several types share the name
- **`@param`** `limit` [Integer, nil] memories at most, latest event first
- **`@return`** [Focus] a new instance of Focus

### `nothing_to_draw()` <a id="method-i-nothing_to_draw"></a> <a id="nothing_to_draw-instance_method"></a>
- **`@return`** [String] why there is no page to write

### `rows()` <a id="method-i-rows"></a> <a id="rows-instance_method"></a>
Read the entity's latest memories, the entities they mention and the files
they came from
- **`@return`** [Hash] { entity: { id:, name:, type: }, nodes:, mentions:, parents:, sources: } as
plain rows, mentions being node id => [{ id:, name:, type:, aliases: }]
