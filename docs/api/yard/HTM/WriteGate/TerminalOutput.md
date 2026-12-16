# Module HTM::WriteGate::TerminalOutput <a id="module-HTM-WriteGate-TerminalOutput"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/write_gate/signals.rb |

Terminal and package-manager output: shell prompts, bundler, npm, pip, cargo,
apt, docker and git progress lines, ANSI escapes, progress bars and
timestamped log lines.

## Constants
### `MIN_LINES` <a id="constant-MIN_LINES"></a> <a id="MIN_LINES-constant"></a>
Fewer recognised lines than this never score: a memory may quote a command

### `PATTERN` <a id="constant-PATTERN"></a> <a id="PATTERN-constant"></a>
Not documented.

### `PATTERNS` <a id="constant-PATTERNS"></a> <a id="PATTERNS-constant"></a>
One pattern per kind of line

## Public Class Methods
### `score(text)` <a id="method-c-score"></a> <a id="score-class_method"></a>
- **`@param`** `text` [String]
- **`@return`** [Float] share of the text that is terminal output, 0.0 with fewer than MIN_LINES such lines
