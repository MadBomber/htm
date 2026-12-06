# Module HTM::Admin::EntityCommands <a id="module-HTM-Admin-EntityCommands"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/admin/entity_commands.rb |

What the entity commands share (`htm entities ...`, `htm enrich
process_entities`, the statistics): finding an entity from a command line,
counting entities, extracting a node's entities, and the rebuild that asks
first.

The module functions print nothing; Console runs rebuild against a given
terminal.

## Public Class Methods
### `by_type(rows)` <a id="method-c-by_type"></a> <a id="by_type-class_method"></a>
- **`@param`** `rows` [Array<#[]>] rows with :entity_type and :count
- **`@return`** [Hash{String => Integer}] count per type, largest first (ties by name)

### `counts()` <a id="method-c-counts"></a> <a id="counts-class_method"></a>
Entity counts across memory
- **`@return`** [Hash] { total:, merged:, aliases:, mentions:, by_type: } where total counts the
entities standing for themselves, merged those merged into another, mentions the
node_entities rows on active nodes, and by_type the total per type, largest first

### `extract!(node)` <a id="method-c-extract-21"></a> <a id="extract!-class_method"></a>
Extract `node`'s entities with the LLM and store them in place of the mentions
it had; its propositions inherit them again
(HTM::Jobs::GenerateEntitiesJob.rebuild)
- **`@param`** `node` [HTM::Models::Node]
- **`@raise`** [HTM::Admin::Error] when extraction failed (the node's mentions are unchanged)
- **`@return`** [Integer] mentions the node has afterwards

### `find(name, type = nil, option: '--type')` <a id="method-c-find"></a> <a id="find-class_method"></a>
The entity a command-line NAME stands for: a name, an alias or an id
- **`@param`** `name` [String]
- **`@param`** `type` [String, nil] entity type, for a name several types share
- **`@param`** `option` [String] the command's option that takes the type, for the error message
- **`@raise`** [HTM::NotFoundError] when memory knows no such entity
- **`@raise`** [HTM::Admin::Error] when the name stands for several entities, or no entity has the type
- **`@return`** [HTM::Models::Entity] the canonical entity

### `known_entity(pair)` <a id="method-c-known_entity"></a> <a id="known_entity-class_method"></a>
- **`@raise`** [HTM::Admin::Error] unless both are there and the type is configured
- **`@return`** [Hash] { name:, type: } from "NAME:TYPE"

### `known_type!(type)` <a id="method-c-known_type-21"></a> <a id="known_type!-class_method"></a>
- **`@param`** `type` [String, nil] an entity type a command filters or looks up by; several separated by commas
- **`@raise`** [HTM::Admin::Error] naming the known types (the configured ones and those stored
entities have), unless it is one of them
- **`@return`** [String, nil] +type+

### `merged_reference(name)` <a id="method-c-merged_reference"></a> <a id="merged_reference-class_method"></a>
What names a merged entity for `htm entities unmerge`: its own name, or its id
when `name` is digits and no merged entity is called that
- **`@param`** `name` [String]
- **`@return`** [String, Integer]

### `nodes_awaiting_entities()` <a id="method-c-nodes_awaiting_entities"></a> <a id="nodes_awaiting_entities-class_method"></a>
- **`@return`** [Sequel::Dataset] active nodes with no entity mention that extraction has not
examined yet, less the propositions the propositions job stored (they inherit theirs
from their sources; a file chunk or a node remembered as extracted is extracted);
an examined node carries HTM::EnrichmentStamp's entities stamp

### `nodes_with_entities()` <a id="method-c-nodes_with_entities"></a> <a id="nodes_with_entities-class_method"></a>
- **`@return`** [Integer] active nodes that mention an entity

### `parse_known(pairs)` <a id="method-c-parse_known"></a> <a id="parse_known-class_method"></a>
Entities from NAME:TYPE arguments (`htm remember --entities`). The type
follows the last colon, so a name may contain colons.
- **`@param`** `pairs` [Array<String>, nil] e.g. ["Alice Chen:person", "Globex:organization"]
- **`@raise`** [HTM::Admin::Error] for an argument without a name or a type
- **`@return`** [Array<Hash>] [{ name:, type: }]

### `rebuild(confirm: nil)` <a id="method-c-rebuild"></a> <a id="rebuild-class_method"></a>
Extract every node's entities again, after confirmation (see Console#rebuild)
- **`@param`** `confirm` [Boolean, nil] skip the confirmation prompt (--yes)
- **`@return`** [Hash, nil] { ok:, failed: }, nil when aborted

### `rebuild_plan(node_count, mentions)` <a id="method-c-rebuild_plan"></a> <a id="rebuild_plan-class_method"></a>
What rebuild will do, for the confirmation prompt
- **`@param`** `node_count` [Integer] nodes to extract from
- **`@param`** `mentions` [Integer] mentions stored now
- **`@return`** [Array<String>]

### `type!(type, types = HTM.config.entity_types)` <a id="method-c-type-21"></a> <a id="type!-class_method"></a>
- **`@param`** `type` [String] an entity type from the command line
- **`@param`** `types` [Array<String>] the configured types
- **`@raise`** [HTM::Admin::Error] naming the configured types, unless it is one of them
- **`@return`** [String] +type+

### `type_error()` <a id="method-c-type_error"></a> <a id="type_error-class_method"></a>
Runs the block, which checks an entity type (HTM::NodeView)
- **`@raise`** [HTM::Admin::Error] with the check's message as the command line prints it

### `type_list(by_type)` <a id="method-c-type_list"></a> <a id="type_list-class_method"></a>
- **`@return`** [String] "person 3, organization 2", or "none"

### `typed(filters)` <a id="method-c-typed"></a> <a id="typed-class_method"></a>
- **`@param`** `filters` [Hash] search filters, maybe with entity_type:
- **`@raise`** [HTM::Admin::Error] for an entity_type that is not known (see known_type!)
- **`@return`** [Hash] +filters+
