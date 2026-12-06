# Class HTM::SearchFilters <a id="class-HTM-SearchFilters"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/search_filters.rb |

The filters every search applies, beyond its query: a timeframe, a metadata
containment, which time axis the timeframe reads, and a point in time the
memories must have been valid at.

Time axes:
*   :event (default) - when the memory happened. A node matches a range when
    its span [occurred_at, occurred_until] overlaps it, so a digest covering
    March is found by a search for mid-March.
*   :recorded - when HTM stored the node (created_at)

as_of keeps only nodes whose state was true at that moment:
COALESCE(valid_from, occurred_at) <= as_of, and valid_until NULL or later.

statuses keeps only nodes with one of those epistemic statuses; min_confidence
keeps nodes rated at least that confident (an unrated node counts as 1.0).

entity, entities, entity_match and entity_type keep only nodes that mention
those entities (see HTM::EntityScope, which build resolves them into): a name,
an alias, an id or an Entity each stand for the entity and everything merged
into it, and a name nobody knows matches no node.

**`@example`**
```ruby
filters = HTM::SearchFilters.build(timeframe: range, as_of: Time.utc(2026, 3, 1))
filters.conditions(table_alias: 'n') # => ["(...)", "(...)"]
```

## Constants
### `DEFAULTS` <a id="constant-DEFAULTS"></a> <a id="DEFAULTS-constant"></a>
build's options and their defaults

### `ENTITY_OPTIONS` <a id="constant-ENTITY_OPTIONS"></a> <a id="ENTITY_OPTIONS-constant"></a>
The options build resolves into entity_scope

## Attributes
### `as_of` [R] <a id="attribute-i-as_of"></a> <a id="as_of-instance_method"></a>
Returns the value of attribute as_of
- **`@return`** [Object] the current value of as_of

### `entity_scope` [R] <a id="attribute-i-entity_scope"></a> <a id="entity_scope-instance_method"></a>
Returns the value of attribute entity_scope
- **`@return`** [Object] the current value of entity_scope

### `metadata` [R] <a id="attribute-i-metadata"></a> <a id="metadata-instance_method"></a>
Returns the value of attribute metadata
- **`@return`** [Object] the current value of metadata

### `min_confidence` [R] <a id="attribute-i-min_confidence"></a> <a id="min_confidence-instance_method"></a>
Returns the value of attribute min_confidence
- **`@return`** [Object] the current value of min_confidence

### `statuses` [R] <a id="attribute-i-statuses"></a> <a id="statuses-instance_method"></a>
Returns the value of attribute statuses
- **`@return`** [Object] the current value of statuses

### `time_axis` [R] <a id="attribute-i-time_axis"></a> <a id="time_axis-instance_method"></a>
Returns the value of attribute time_axis
- **`@return`** [Object] the current value of time_axis

### `timeframe` [R] <a id="attribute-i-timeframe"></a> <a id="timeframe-instance_method"></a>
Returns the value of attribute timeframe
- **`@return`** [Object] the current value of timeframe

## Public Class Methods
### `build(**options)` <a id="method-c-build"></a> <a id="build-class_method"></a>
- **`@param`** `options` [Hash] any of:
- **`@param`** `timeframe` [nil, Range, Array<Range>] normalized time range(s)
- **`@param`** `metadata` [Hash, nil] metadata the node must contain
- **`@param`** `time_axis` [Symbol, String] :event or :recorded
- **`@param`** `as_of` [Time, nil] moment the node's state must have been valid
- **`@param`** `statuses` [Array<String>, nil] epistemic statuses to keep (nil keeps all)
- **`@param`** `min_confidence` [Float, nil] lowest confidence to keep
- **`@param`** `entity` [HTM::Models::Entity, Integer, String, nil] entity the node must mention
- **`@param`** `entities` [Array, nil] several such entities
- **`@param`** `entity_match` [Symbol] :any (default) or :all of the entities
- **`@param`** `entity_type` [String, Symbol, Array, nil] type(s) of entity the node must mention
- **`@raise`** [ArgumentError] for an unknown time axis
- **`@raise`** [HTM::ValidationError] for an unknown entity_match or a malformed entity_type
- **`@return`** [SearchFilters]

### `none()` <a id="method-c-none"></a> <a id="none-class_method"></a>
- **`@return`** [SearchFilters] filters that keep every active node

## Public Instance Methods
### `and_sql(table_alias: nil)` <a id="method-i-and_sql"></a> <a id="and_sql-instance_method"></a>
- **`@return`** [String] the conditions as an "AND ..." suffix; "" without any

### `apply(dataset)` <a id="method-i-apply"></a> <a id="apply-instance_method"></a>
A dataset of nodes narrowed by these filters
- **`@param`** `dataset` [Sequel::Dataset] of nodes, the table unaliased
- **`@return`** [Sequel::Dataset]

### `cache_key()` <a id="method-i-cache_key"></a> <a id="cache_key-instance_method"></a>
- **`@return`** [Array] values identifying these filters in a cache key

### `conditions(table_alias: nil)` <a id="method-i-conditions"></a> <a id="conditions-instance_method"></a>
SQL conditions to AND into a WHERE clause
- **`@param`** `table_alias` [String, nil] alias of the nodes table
- **`@return`** [Array<String>]

### `time_column()` <a id="method-i-time_column"></a> <a id="time_column-instance_method"></a>
- **`@return`** [String] the column results are ordered and aged by
