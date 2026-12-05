# Class HTM::NodeEnrichment <a id="class-HTM-NodeEnrichment"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/node_enrichment.rb |

Starts the enrichment of a remembered node: links manual tags right away and
enqueues the background jobs that add its embedding, extracted tags and (when
enabled) propositions. Enqueue failures are logged, never raised, so
remembering never fails because a job backend is down.

## Public Instance Methods
### `add_manual_tags(tags)` <a id="method-i-add_manual_tags"></a> <a id="add_manual_tags-instance_method"></a>
Links manual tags to a node that already existed
- **`@param`** `tags` [Array<String>] Manual tags
- **`@return`** [void]

### `enrich_new(tags:, status: 'asserted')` <a id="method-i-enrich_new"></a> <a id="enrich_new-instance_method"></a>
Enrichment for a newly created node
- **`@param`** `tags` [Array<String>] Manual tags to link now
- **`@param`** `status` [String] the node's epistemic status; extracted nodes
(propositions, file chunks) get no proposition job
- **`@return`** [void]

### `initialize(node_id, robot_id:)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `node_id` [Integer] ID of the remembered node
- **`@param`** `robot_id` [Integer] ID of the robot that remembered it
- **`@return`** [NodeEnrichment] a new instance of NodeEnrichment

### `link_tag_with_ancestors(tag_name)` <a id="method-i-link_tag_with_ancestors"></a> <a id="link_tag_with_ancestors-instance_method"></a>
Links a tag and all its ancestors to the node. For
"database:postgresql:extensions" that is "database", "database:postgresql" and
"database:postgresql:extensions".
- **`@param`** `tag_name` [String] Hierarchical tag name
- **`@return`** [void]
