# Module HTM::EntityPropagation <a id="module-HTM-EntityPropagation"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/entity_propagation.rb |

Entity Propagation - how propositions get their entities.

A proposition never gets an LLM entity call. It inherits from the node it was
extracted from: an entity the source mentions is linked to the proposition
when one of the entity's names (its canonical name, an alias, or a text the
source wrote it as) appears in the proposition's text as a whole word,
whatever the case. Plain string matching, no LLM.

The entities job and the propositions job of a node run in parallel, so both
call .to_propositions when they finish: whichever runs last finds both the
source's mentions and the propositions. Repeating it changes nothing (mentions
are unique per node, entity and surface text).

**`@example`**
```ruby
HTM::EntityPropagation.to_propositions(source_node)  # => 3 (mentions linked)
```

## Public Class Methods
### `candidate(entity_id, names, rows)` <a id="method-c-candidate"></a> <a id="candidate-class_method"></a>
One entity as a source mentions it
- **`@param`** `entity_id` [Integer]
- **`@param`** `names` [Array<String>] the entity's name and aliases
- **`@param`** `rows` [Array<HTM::Models::NodeEntity>] the source's mentions of it
- **`@return`** [Candidate]

### `candidates_for(node_ids)` <a id="method-c-candidates_for"></a> <a id="candidates_for-class_method"></a>
The entities the given nodes mention, with every name each goes by
- **`@param`** `node_ids` [Array<Integer>] source node ids
- **`@return`** [Array<Candidate>]

### `given_elsewhere(mentions, source_id)` <a id="method-c-given_elsewhere"></a> <a id="given_elsewhere-class_method"></a>
The nodes derived from a node, other than `source_id`, that one of the
mentions is on: they still have the entity from that source
- **`@param`** `mentions` [Sequel::Dataset] node_entities rows of one entity's family
- **`@param`** `source_id` [Integer] the source that no longer counts
- **`@return`** [Sequel::Dataset] their ids (from_node_id)

### `inherit(proposition)` <a id="method-c-inherit"></a> <a id="inherit-class_method"></a>
Link to one proposition the entities of the nodes it was derived from
- **`@param`** `proposition` [HTM::Models::Node]
- **`@return`** [Array<HTM::Models::NodeEntity>] the mentions found in it

### `known_names(entity_ids)` <a id="method-c-known_names"></a> <a id="known_names-class_method"></a>
The name and aliases of each entity
- **`@param`** `entity_ids` [Array<Integer>]
- **`@return`** [Hash{Integer => Array<String>}]

### `link_matches(node, candidates)` <a id="method-c-link_matches"></a> <a id="link_matches-class_method"></a>
Record a mention on a node for every candidate entity its content names
- **`@param`** `node` [HTM::Models::Node]
- **`@param`** `candidates` [Array<Candidate>]
- **`@return`** [Array<HTM::Models::NodeEntity>]

### `retract(source_id, entity)` <a id="method-c-retract"></a> <a id="retract-class_method"></a>
Take an entity back from the propositions of a source node: the mentions of it
(under any name, its whole family) that they inherited go, except on a
proposition another of its sources still gives the entity to. The source's own
mentions are the caller's.
- **`@param`** `source_id` [Integer] the node the entity is being removed from
- **`@param`** `entity` [HTM::Models::Entity, Integer] the entity
- **`@return`** [Integer] mentions removed from propositions

### `source_ids(node)` <a id="method-c-source_ids"></a> <a id="source_ids-class_method"></a>
Ids of the nodes a node was derived from
- **`@param`** `node` [HTM::Models::Node]
- **`@return`** [Array<Integer>]

### `to_propositions(source)` <a id="method-c-to_propositions"></a> <a id="to_propositions-class_method"></a>
Link the entities of a source node to the propositions derived from it that
name them
- **`@param`** `source` [HTM::Models::Node] a node with propositions (derived_from links)
- **`@return`** [Integer] mentions found in its propositions
