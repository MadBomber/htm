# Module HTM::WriteGate <a id="module-HTM-WriteGate"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/write_gate.rb, lib/htm/write_gate/secrets.rb, lib/htm/write_gate/signals.rb |

The gate in front of memory: scores content as noise and finds secrets in it
before it is stored. Deterministic, patterns and arithmetic only: no LLM call,
the same answer every time.

The noise score is the highest of the signals that fire, not their sum, so
several weak signals never add up to a rejection. A word that marks a memory
as worth keeping ("decision", "prefer", "convention", "always", "never") caps
the score below any sensible threshold. A secret, and a match of the user's
own write_gate.ignore_patterns, is never capped.

Nothing here ever returns, logs or raises the text of a secret: only its label
("aws_access_key").

- **`@see`** `HTM::WriteGate::Secrets` the secret shapes that ship

**`@example`**
```ruby
assessment = HTM::WriteGate.assess(content)
assessment.score    # => 0.94
assessment.reasons  # => ["looks like a stack trace"]
assessment.secrets  # => []
```

## Constants
### `FIRE_FLOOR` <a id="constant-FIRE_FLOOR"></a> <a id="FIRE_FLOOR-constant"></a>
A signal scoring below this has not fired

### `KEEP_CAP` <a id="constant-KEEP_CAP"></a> <a id="KEEP_CAP-constant"></a>
The most a noise score can be when the content has a keep-word

### `KEEP_WORDS` <a id="constant-KEEP_WORDS"></a> <a id="KEEP_WORDS-constant"></a>
Words that mark a memory as worth keeping

### `MODES` <a id="constant-MODES"></a> <a id="MODES-constant"></a>
write_gate.mode: off stores everything unexamined, warn stores and logs,
strict raises HTM::RejectedError

### `NOISE_SIGNALS` <a id="constant-NOISE_SIGNALS"></a> <a id="NOISE_SIGNALS-constant"></a>
The noise signals, each a module with score(text) => 0.0..1.0

### `REASONS` <a id="constant-REASONS"></a> <a id="REASONS-constant"></a>
Why each signal fired, in words that never quote the content

### `SCOPES` <a id="constant-SCOPES"></a> <a id="SCOPES-constant"></a>
What is assessed: everything, secrets only (file chunks), or nothing

### `STAMP_KEY` <a id="constant-STAMP_KEY"></a> <a id="STAMP_KEY-constant"></a>
The metadata key a stored assessment lives under

## Public Class Methods
### `assess(content, scope: :all, ignore_patterns: HTM.config.write_gate_ignore_patterns)` <a id="method-c-assess"></a> <a id="assess-class_method"></a>
Assess content without storing or logging anything
- **`@param`** `content` [String]
- **`@param`** `scope` [Symbol] :all, or :secrets to look for secrets only
- **`@param`** `ignore_patterns` [Array<Regexp>] default: write_gate.ignore_patterns
- **`@return`** [Assessment]

### `build(noise, ignored, secrets, capped:)` <a id="method-c-build"></a> <a id="build-class_method"></a>
- **`@param`** `noise` [Hash{Symbol => Float}] noise signals that fired (subject to the cap)
- **`@param`** `ignored` [Hash{Symbol => Float}] the ignore_pattern signal, when it fired
- **`@param`** `secrets` [Array<String>] labels
- **`@param`** `capped` [Boolean] whether a keep-word caps the noise score
- **`@return`** [Assessment]

### `file_scope()` <a id="method-c-file_scope"></a> <a id="file_scope-class_method"></a>
- **`@return`** [Symbol] the scope a loaded file's chunks are screened with: a
document may hold a stack trace, so never :all

### `fired(scores)` <a id="method-c-fired"></a> <a id="fired-class_method"></a>
- **`@param`** `scores` [Hash{Symbol => Float}]
- **`@return`** [Hash{Symbol => Float}] the signals that fired

### `keep?(text)` <a id="method-c-keep-3F"></a> <a id="keep?-class_method"></a>
- **`@param`** `text` [String]
- **`@return`** [Boolean] whether the text has a keep-word

### `noise_threshold()` <a id="method-c-noise_threshold"></a> <a id="noise_threshold-class_method"></a>
- **`@return`** [Float] write_gate.noise_threshold

### `screen(content, scope: :all, mode: HTM.config.write_gate_mode, subject: 'Content')` <a id="method-c-screen"></a> <a id="screen-class_method"></a>
Apply write_gate.mode to content about to be stored
- **`@param`** `content` [String]
- **`@param`** `scope` [Symbol] :all, :secrets or :none (see SCOPES)
- **`@param`** `mode` [Symbol] default: write_gate.mode
- **`@param`** `subject` [String] what is being stored, for the message ("Content", "File notes.md")
- **`@raise`** [HTM::RejectedError] in strict mode, for noise or a secret
- **`@raise`** [HTM::ConfigurationError] for a mode that is none of MODES (a typo must not pass as warn)
- **`@return`** [Assessment, nil] the assessment when warn mode let flagged content through, else nil

### `stamped(metadata, assessment, now: Time.now)` <a id="method-c-stamped"></a> <a id="stamped-class_method"></a>
- **`@param`** `metadata` [Hash] a node's metadata
- **`@param`** `assessment` [Assessment, nil] what #screen returned
- **`@return`** [Hash] metadata, with the assessment under STAMP_KEY when there is one

### `verdict(assessment)` <a id="method-c-verdict"></a> <a id="verdict-class_method"></a>
- **`@param`** `assessment` [Assessment]
- **`@return`** [String] "was flagged by the write gate: <reasons>", labels only
