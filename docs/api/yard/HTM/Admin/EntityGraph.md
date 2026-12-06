# Class HTM::Admin::EntityGraph <a id="class-HTM-Admin-EntityGraph"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/admin/entity_graph.rb |

`htm entities graph`: write an interactive force-directed graph of entities as
one self-contained, dark-themed HTML file. It draws the page `htm tags graph`
draws (TagGraph.page_data, publish and the template behind them) with other
nodes and wording.

With an entity: that entity, the memories that mention it and the entities
those memories also mention, each mention a link. Without: the most mentioned
entities, two of them linked when one memory mentions both.

Reading the database (Focus#rows, Overview#rows) is kept apart from shaping
the data (EntityGraph::Shape), so each can be tested on its own.

**`@example`**
```ruby
HTM::Admin::EntityGraph.for("Globex").write(path: "globex.html")
HTM::Admin::EntityGraph.for(type: "person", limit: 100).write
```

## Constants
### `DEFAULT_PATH` <a id="constant-DEFAULT_PATH"></a> <a id="DEFAULT_PATH-constant"></a>
Not documented.

## Public Class Methods
### `for(name = nil, **scope)` <a id="method-c-for"></a> <a id="for-class_method"></a>
The graph of one entity, or the overview without a name
- **`@param`** `name` [String, nil] an entity's name, alias or id
- **`@param`** `scope` [Hash] type: (of +name+ when several types share it, else the only type shown)
and limit: (memories of an entity, or entities, at most)
- **`@return`** [EntityGraph]

## Public Instance Methods
### `write(path: DEFAULT_PATH, title: nil, d3_js: :fetch, out: $stdout)` <a id="method-i-write"></a> <a id="write-instance_method"></a>
Write the graph page
- **`@param`** `path` [String] Output file
- **`@param`** `title` [String, nil] Page title; defaults to one naming the entity
- **`@param`** `d3_js` [String, nil, Symbol] as for TagGraph.write
- **`@param`** `out` [IO]
- **`@raise`** [HTM::NotFoundError, HTM::Admin::Error] for an unknown or shared name
- **`@return`** [String, nil] the path written, nil when there is nothing to draw
