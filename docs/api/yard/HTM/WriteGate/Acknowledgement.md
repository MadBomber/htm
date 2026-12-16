# Module HTM::WriteGate::Acknowledgement <a id="module-HTM-WriteGate-Acknowledgement"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/write_gate/signals.rb |

Trivial acknowledgements: "ok", "Done.", "thanks, got it".

## Constants
### `MAX_LENGTH` <a id="constant-MAX_LENGTH"></a> <a id="MAX_LENGTH-constant"></a>
Longer content is never an acknowledgement, whatever it says

### `PATTERN` <a id="constant-PATTERN"></a> <a id="PATTERN-constant"></a>
Not documented.

### `PHRASES` <a id="constant-PHRASES"></a> <a id="PHRASES-constant"></a>
Not documented.

## Public Class Methods
### `normalize(text)` <a id="method-c-normalize"></a> <a id="normalize-class_method"></a>
- **`@param`** `text` [String]
- **`@return`** [String] lowercase, punctuation dropped, single spaces; "" when over MAX_LENGTH

### `score(text)` <a id="method-c-score"></a> <a id="score-class_method"></a>
- **`@param`** `text` [String]
- **`@return`** [Float] 1.0 when the text is nothing but acknowledgements, else 0.0
