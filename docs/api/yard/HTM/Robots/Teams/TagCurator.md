# Class HTM::Robots::Teams::TagCurator <a id="class-HTM-Robots-Teams-TagCurator"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::Robots::Team](../Team.md) |
| **Defined in** | lib/htm/robots/teams/tag_curator.rb |

Keeps the tag hierarchy free of near-duplicates: plurals, spelling variants
and the same concept filed under two parents.

Candidates are pairs of active tags whose names pg_trgm finds similar. Tags
have no metadata column, so reviewed pairs are remembered for the life of the
process.

## Constants
### `SLUG` <a id="constant-SLUG"></a> <a id="SLUG-constant"></a>
Not documented.

### `SYSTEM_PROMPT` <a id="constant-SYSTEM_PROMPT"></a> <a id="SYSTEM_PROMPT-constant"></a>
Not documented.

## Public Class Methods
### `pair_key(pair)` <a id="method-c-pair_key"></a> <a id="pair_key-class_method"></a>
The same key for a pair whichever way round its tags come

## Public Instance Methods
### `brief(pair)` <a id="method-i-brief"></a> <a id="brief-instance_method"></a>
Not documented.

### `initialize()` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@return`** [TagCurator] a new instance of TagCurator

### `pending(limit)` <a id="method-i-pending"></a> <a id="pending-instance_method"></a>
Not documented.

### `tool_classes()` <a id="method-i-tool_classes"></a> <a id="tool_classes-instance_method"></a>
Not documented.
