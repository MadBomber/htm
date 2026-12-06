# Class HTM::Jobs::GenerateEntitiesJob <a id="class-HTM-Jobs-GenerateEntitiesJob"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | [HTM::Jobs::FailureLogging](FailureLogging.md), [HTM::Jobs::NodeLookup](NodeLookup.md) |
| **Defined in** | lib/htm/jobs/generate_entities_job.rb |

Background job to find the named entities a node mentions and link the node to
them.

A source node or file chunk gets one extraction call (HTM::EntityService);
each mention is resolved to an entity and stored (HTM::EntityResolver), then
handed down to the propositions already derived from the node
(HTM::EntityPropagation). A proposition gets no extraction call: it inherits
from its sources. Only a node the propositions job stored counts as one
(HTM::Models::Node#extracted_proposition?); a file chunk, or a node remembered
with status extracted, is extracted like any other. A node that gained
mentions gets its relationship edges recomputed (GenerateRelationshipsJob), as
it does after tagging.

Every extraction that succeeds, whether it finds mentions or none, stamps the
node (HTM::EnrichmentStamp, metadata.enrichment.entities), so `htm enrich
process_entities` does not ask about it again. A failed extraction or an open
circuit leaves no stamp.

- **`@see`** `ADR-016:` Async Embedding and Tag Generation

## Constants
### `KNOWN_FAILURES` <a id="constant-KNOWN_FAILURES"></a> <a id="KNOWN_FAILURES-constant"></a>
Failures expected from extraction and storage

### `STAMP` <a id="constant-STAMP"></a> <a id="STAMP-constant"></a>
What the job stamps a node it has examined with (HTM::EnrichmentStamp)

## Public Class Methods
### `existing_entities(config = HTM.config)` <a id="method-c-existing_entities"></a> <a id="existing_entities-class_method"></a>
The known entity names shown to the extractor, by type
- **`@param`** `config` [HTM::Config]
- **`@return`** [Hash{String => Array<String>}]

### `perform(node_id:)` <a id="method-c-perform"></a> <a id="perform-class_method"></a>
Generate entity mentions for a node
- **`@param`** `node_id` [Integer] ID of the node to process

### `rebuild(node_id:)` <a id="method-c-rebuild"></a> <a id="rebuild-class_method"></a>
Replace a node's mentions with freshly found ones. A source node or file chunk
is extracted again, and only when that succeeds are its old mentions deleted
and the new ones stored; the propositions derived from it then lose their
mentions and inherit again. A proposition only inherits again. A node
extracted again is stamped as examined afresh. Mentions linked by hand
(HTM::EntityResolver.link) are not told apart and go too.
- **`@param`** `node_id` [Integer] ID of the node to process
- **`@return`** [Integer, nil] mentions the node has afterwards; nil when the
node is gone or extraction failed (its mentions are then unchanged)
