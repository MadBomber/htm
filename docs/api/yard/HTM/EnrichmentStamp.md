# Module HTM::EnrichmentStamp <a id="module-HTM-EnrichmentStamp"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/enrichment_stamp.rb |

How an enrichment step remembers which nodes it has examined: a timestamp
under metadata.enrichment.<kind>, written without touching updated_at (the way
the robot teams stamp metadata.robot_review). It tells a node the step found
nothing in from one it has not seen yet.

**`@example`**
```ruby
HTM::EnrichmentStamp.mark(node.id, :entities)
HTM::Models::Node.exclude(HTM::EnrichmentStamp.stamped(:entities))
```

## Constants
### `KEY` <a id="constant-KEY"></a> <a id="KEY-constant"></a>
The metadata key the stamps live under

## Public Class Methods
### `clear(node_id, kind)` <a id="method-c-clear"></a> <a id="clear-class_method"></a>
Removes node `node_id`'s stamp for `kind`, so the step examines it again
- **`@param`** `node_id` [Integer]
- **`@param`** `kind` [Symbol, String]
- **`@return`** [Integer] rows updated

### `mark(node_id, kind, now: Time.now)` <a id="method-c-mark"></a> <a id="mark-class_method"></a>
Stamps node `node_id` as examined for `kind`, replacing an earlier stamp
- **`@param`** `node_id` [Integer]
- **`@param`** `kind` [Symbol, String] the enrichment step, e.g. :entities
- **`@param`** `now` [Time]
- **`@return`** [Integer] rows updated

### `stamped(kind)` <a id="method-c-stamped"></a> <a id="stamped-class_method"></a>
SQL condition: the node carries a stamp for `kind`
- **`@param`** `kind` [Symbol, String]
- **`@return`** [Sequel::LiteralString]
