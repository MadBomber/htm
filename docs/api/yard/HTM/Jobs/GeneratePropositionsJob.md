# Class HTM::Jobs::GeneratePropositionsJob <a id="class-HTM-Jobs-GeneratePropositionsJob"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | [HTM::Jobs::FailureLogging](FailureLogging.md), [HTM::Jobs::NodeLookup](NodeLookup.md) |
| **Defined in** | lib/htm/jobs/generate_propositions_job.rb |

Background job to extract propositions from nodes and create new nodes

- **`@see`** `PropositionService`

## Public Class Methods
### `extract_for(node)` <a id="method-c-extract_for"></a> <a id="extract_for-class_method"></a>
The propositions of `node`, extracted with what is known around it (see
HTM::PropositionContext)
- **`@param`** `node` [HTM::Models::Node]
- **`@return`** [Array<HTM::PropositionService::Proposition>] text and speaker of each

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

### `restated?(existing, source)` <a id="method-c-restated-3F"></a> <a id="restated?-class_method"></a>
Counts `existing`, a proposition already stored, as stated once more because
`source` says it too: its restated_count goes up by one and it is linked
derived_from `source` as well. The link makes a re-run over the same source
count nothing. Left alone are a proposition `source` already yields, anything
that is not an active proposition of this job, and file chunks on either side
(a chunk's propositions follow the file's re-sync, which would drop the count
with them).
- **`@param`** `existing` [HTM::Models::Node] the stored node holding the text
- **`@param`** `source` [HTM::Models::Node] the node the text was extracted from now
- **`@return`** [Boolean] true when the restatement was counted

### `store_proposition(text, source:, robot_id:, speaker: nil)` <a id="method-c-store_proposition"></a> <a id="store_proposition-class_method"></a>
Store `text` as a proposition of `source`, linked derived_from it. Text
already stored is not stored again: a proposition soft-deleted with its old
chunk is revived and linked to `source`, and an active proposition extracted
from another source counts one more statement (see .restated?). Each
proposition takes the source's event time, unless it states its own (read
relative to when the source was recorded).
- **`@param`** `text` [String]
- **`@param`** `source` [HTM::Models::Node]
- **`@param`** `robot_id` [Integer]
- **`@param`** `speaker` [String, nil] who said it; stored as metadata.speaker
of a new proposition node
- **`@return`** [HTM::Models::Node, nil] the node created or revived; nil
when the text was already stored
- **`@yieldparam`** `node` [HTM::Models::Node] a new proposition node, to enrich
