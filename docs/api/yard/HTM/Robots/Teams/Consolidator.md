# Class HTM::Robots::Teams::Consolidator <a id="class-HTM-Robots-Teams-Consolidator"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::Robots::Team](../Team.md) |
| **Defined in** | lib/htm/robots/teams/consolidator.rb |

Folds near-duplicate memories into one.

Each unreviewed node is paired with its nearest neighbor by embedding; only
pairs closer than consolidator.max_distance (cosine) reach a robot. A
proposition is never compared with the node it was extracted from. A close
pair whose entities disagree (each memory names an entity of a type that the
other does not, see HTM::EntityAgreement) is about different things and is
cleared without a robot.

## Constants
### `SLUG` <a id="constant-SLUG"></a> <a id="SLUG-constant"></a>
Not documented.

### `SYSTEM_PROMPT` <a id="constant-SYSTEM_PROMPT"></a> <a id="SYSTEM_PROMPT-constant"></a>
Not documented.

## Public Instance Methods
### `brief(pair)` <a id="method-i-brief"></a> <a id="brief-instance_method"></a>
Not documented.

### `pending(limit)` <a id="method-i-pending"></a> <a id="pending-instance_method"></a>
Not documented.

### `tool_classes()` <a id="method-i-tool_classes"></a> <a id="tool_classes-instance_method"></a>
Not documented.
