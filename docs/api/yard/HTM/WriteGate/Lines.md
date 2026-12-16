# Module HTM::WriteGate::Lines <a id="module-HTM-WriteGate-Lines"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/write_gate/signals.rb |

The lines of a text and how much of it a set of them is. The line signals
score by characters, not line count, so one long paragraph of prose outweighs
the three short lines of output quoted under it.

## Public Class Methods
### `of(text)` <a id="method-c-of"></a> <a id="of-class_method"></a>
- **`@param`** `text` [String]
- **`@return`** [Array<String>] the non-blank lines, without trailing whitespace

### `share(lines, matched)` <a id="method-c-share"></a> <a id="share-class_method"></a>
- **`@param`** `lines` [Array<String>] every non-blank line
- **`@param`** `matched` [Array<String>] the lines a signal recognised
- **`@return`** [Float] share of the characters that are on matched lines, 0.0 to 1.0
