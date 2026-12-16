# Class HTM::Models::RecallLog <a id="class-HTM-Models-RecallLog"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/models/recall_log.rb |

RecallLog: one recall and the nodes it returned.

Written by HTM::RecallLog.record while recall_log.enabled is set; read through
HTM::RecallLog.recent and HTM::RecallLog.for_node. A row holds the query, the
options that narrowed it (filters), the robot, and the returned node ids with
their scores (results, and node_ids for lookups). It never holds memory
content.

## Public Instance Methods
### `validate()` <a id="method-i-validate"></a> <a id="validate-instance_method"></a>
Not documented.
