# Module HTM::WriteGate::StackTrace <a id="module-HTM-WriteGate-StackTrace"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/write_gate/signals.rb |

Stack traces: Ruby, Python, Java, JavaScript, .NET, Go and Rust frames.

## Constants
### `MIN_FRAMES` <a id="constant-MIN_FRAMES"></a> <a id="MIN_FRAMES-constant"></a>
Fewer frames than this never score: a memory may name the line that failed

### `PATTERN` <a id="constant-PATTERN"></a> <a id="PATTERN-constant"></a>
Not documented.

### `PATTERNS` <a id="constant-PATTERNS"></a> <a id="PATTERNS-constant"></a>
One pattern per kind of frame line

### `PYTHON_FRAME` <a id="constant-PYTHON_FRAME"></a> <a id="PYTHON_FRAME-constant"></a>
A Python frame; the source line printed under it belongs to the trace too

## Public Class Methods
### `frame?(line, previous)` <a id="method-c-frame-3F"></a> <a id="frame?-class_method"></a>
- **`@param`** `line` [String]
- **`@param`** `previous` [String, nil] the line before it
- **`@return`** [Boolean] whether line is a frame, or the source line of the Python frame before it

### `frame_lines(lines)` <a id="method-c-frame_lines"></a> <a id="frame_lines-class_method"></a>
- **`@param`** `lines` [Array<String>] non-blank lines
- **`@return`** [Array<String>] the frame lines, each Python frame with the source line under it

### `score(text)` <a id="method-c-score"></a> <a id="score-class_method"></a>
- **`@param`** `text` [String]
- **`@return`** [Float] share of the text that is stack frames, 0.0 with fewer than MIN_FRAMES frames
