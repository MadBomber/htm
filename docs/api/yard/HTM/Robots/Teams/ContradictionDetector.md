# Class HTM::Robots::Teams::ContradictionDetector <a id="class-HTM-Robots-Teams-ContradictionDetector"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::Robots::Team](../Team.md) |
| **Defined in** | lib/htm/robots/teams/contradiction_detector.rb |

Retires memories that newer memories contradict.

Contradictions are about the same subject but not the same statement, so the
candidates are each unreviewed node's neighbors in the band between
consolidator.max_distance (closer is a duplicate) and
contradiction_detector.max_distance, that share at least one tag. When both
memories mention entities they must also share one (HTM::EntityAgreement):
memories about different people or things do not contradict each other.

## Constants
### `NEIGHBORS` <a id="constant-NEIGHBORS"></a> <a id="NEIGHBORS-constant"></a>
Not documented.

### `SLUG` <a id="constant-SLUG"></a> <a id="SLUG-constant"></a>
Not documented.

### `SYSTEM_PROMPT` <a id="constant-SYSTEM_PROMPT"></a> <a id="SYSTEM_PROMPT-constant"></a>
Not documented.

## Public Instance Methods
### `brief(group)` <a id="method-i-brief"></a> <a id="brief-instance_method"></a>
Not documented.

### `pending(limit)` <a id="method-i-pending"></a> <a id="pending-instance_method"></a>
Not documented.

### `tool_classes()` <a id="method-i-tool_classes"></a> <a id="tool_classes-instance_method"></a>
Not documented.
