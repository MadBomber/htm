# Module HTM::Profile::Context <a id="module-HTM-Profile-Context"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/profile/context.rb |

A profile as the head of a context: a header line and one line per entry, cut
to a token budget by whole entries.

## Public Class Methods
### `block(header, lines, max_tokens = nil, counter: HTM.method(:count_tokens))` <a id="method-c-block"></a> <a id="block-class_method"></a>
The header and as many leading lines as fit the budget. A line is never cut:
when the whole profile does not fit, lines are left out from the end, and when
not even the header and the first line fit, the block is empty. The budget is
never exceeded.
- **`@param`** `header` [String]
- **`@param`** `lines` [Array<String>] one per entry, most important first
- **`@param`** `max_tokens` [Integer, nil] the budget; nil for no limit
- **`@param`** `counter` [#call] counts the tokens of a text
- **`@return`** [Block]
