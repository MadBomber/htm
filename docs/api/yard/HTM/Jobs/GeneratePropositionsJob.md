# Class HTM::Jobs::GeneratePropositionsJob <a id="class-HTM-Jobs-GeneratePropositionsJob"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | [HTM::Jobs::FailureLogging](FailureLogging.md), [HTM::Jobs::NodeLookup](NodeLookup.md) |
| **Defined in** | lib/htm/jobs/generate_propositions_job.rb |

Background job to extract propositions from nodes and create new nodes

- **`@see`** `PropositionService`

## Public Class Methods
### `made_by_this_job?(node)` <a id="method-c-made_by_this_job-3F"></a> <a id="made_by_this_job?-class_method"></a>
True for a proposition this job stored (it carries a derived_from link made by
the job), so propositions never yield propositions. File chunks and other
extracted nodes do get them.
- **`@param`** `node` [HTM::Models::Node]
- **`@return`** [Boolean]

### `perform(node_id:, robot_id:)` <a id="method-c-perform"></a> <a id="perform-class_method"></a>
Generate propositions for a node
- **`@param`** `node_id` [Integer] ID of the node to process
- **`@param`** `robot_id` [Integer] ID of the robot that owns this node

### `store_proposition(text, source:, robot_id:)` <a id="method-c-store_proposition"></a> <a id="store_proposition-class_method"></a>
Store `text` as a proposition of `source`, linked derived_from it. Text
already stored (an earlier extraction, or another node) is skipped, except a
proposition soft-deleted with its old chunk, which is revived and linked to
`source`. Each proposition takes the source's event time, unless it states its
own (read relative to when the source was recorded).
- **`@param`** `text` [String]
- **`@param`** `source` [HTM::Models::Node]
- **`@param`** `robot_id` [Integer]
- **`@return`** [HTM::Models::Node, nil] the node created or revived; nil
when the text was already stored
- **`@yieldparam`** `node` [HTM::Models::Node] a new proposition node, to enrich
