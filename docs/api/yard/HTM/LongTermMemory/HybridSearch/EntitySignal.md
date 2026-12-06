# Module HTM::LongTermMemory::HybridSearch::EntitySignal <a id="module-HTM-LongTermMemory-HybridSearch-EntitySignal"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/long_term_memory/hybrid_search.rb |

The entity signal: which nodes the entities a query names boost

## Public Class Methods
### `values(entities)` <a id="method-c-values"></a> <a id="values-class_method"></a>
- **`@param`** `entities` [Array<HTM::Models::Entity>] the entities the query names
- **`@return`** [String, nil] SQL VALUES rows "(member id, entity id)" pairing
every member of each entity's family with the entity; nil for no entities
