# Module HTM::WriteGate::Dump <a id="module-HTM-WriteGate-Dump"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/write_gate/signals.rb |

Long dumps with few sentence breaks: minified JSON, base64, CSV, hex, a pasted
file. Prose and lists have a break every line or two.

## Constants
### `BREAK` <a id="constant-BREAK"></a> <a id="BREAK-constant"></a>
A sentence end, or the start of a list item

### `DUMP_RUN` <a id="constant-DUMP_RUN"></a> <a id="DUMP_RUN-constant"></a>
Not documented.

### `MAX_SCORE` <a id="constant-MAX_SCORE"></a> <a id="MAX_SCORE-constant"></a>
Never quite certain: it is the weakest of the signals

### `MIN_LENGTH` <a id="constant-MIN_LENGTH"></a> <a id="MIN_LENGTH-constant"></a>
Shorter content is never a dump

### `PROSE_RUN` <a id="constant-PROSE_RUN"></a> <a id="PROSE_RUN-constant"></a>
Average characters per sentence break at which the score starts and peaks

## Public Class Methods
### `run_length(text)` <a id="method-c-run_length"></a> <a id="run_length-class_method"></a>
- **`@param`** `text` [String]
- **`@return`** [Integer] average characters between sentence breaks

### `score(text)` <a id="method-c-score"></a> <a id="score-class_method"></a>
- **`@param`** `text` [String]
- **`@return`** [Float] 0.0 for short or well-punctuated text, up to MAX_SCORE as the breaks thin out
