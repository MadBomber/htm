# Module HTM::WriteGate::IgnorePatterns <a id="module-HTM-WriteGate-IgnorePatterns"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/write_gate/signals.rb |

The user's own patterns (write_gate.ignore_patterns): content that matches one
is never worth storing, whatever else it says.

## Public Class Methods
### `score(text, patterns)` <a id="method-c-score"></a> <a id="score-class_method"></a>
- **`@param`** `text` [String]
- **`@param`** `patterns` [Array<Regexp>]
- **`@return`** [Float] 1.0 when any pattern matches, else 0.0
