# Class HTM::WriteGate::Assessment <a id="class-HTM-WriteGate-Assessment"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/write_gate.rb |

What the gate found in one piece of content

score:   0.0..1.0, the highest signal after the keep-word cap signals: the
signals that fired => their own scores (:secret is 1.0) secrets: labels of the
secrets found, never the secrets capped:  whether a keep-word held the noise
score down

## Attributes
### `capped` [R] <a id="attribute-i-capped"></a> <a id="capped-instance_method"></a>
Returns the value of attribute capped
- **`@return`** [Object] the current value of capped

### `score` [R] <a id="attribute-i-score"></a> <a id="score-instance_method"></a>
Returns the value of attribute score
- **`@return`** [Object] the current value of score

### `secrets` [R] <a id="attribute-i-secrets"></a> <a id="secrets-instance_method"></a>
Returns the value of attribute secrets
- **`@return`** [Object] the current value of secrets

### `signals` [R] <a id="attribute-i-signals"></a> <a id="signals-instance_method"></a>
Returns the value of attribute signals
- **`@return`** [Object] the current value of signals

## Public Instance Methods
### `flagged?(threshold)` <a id="method-i-flagged-3F"></a> <a id="flagged?-instance_method"></a>
- **`@param`** `threshold` [Float]
- **`@return`** [Boolean] whether the gate objects to the content: noise, or any secret

### `noise?(threshold)` <a id="method-i-noise-3F"></a> <a id="noise?-instance_method"></a>
- **`@param`** `threshold` [Float]
- **`@return`** [Boolean] whether the score reaches the threshold

### `reasons()` <a id="method-i-reasons"></a> <a id="reasons-instance_method"></a>
- **`@return`** [Array<String>] why, one phrase per signal that fired, strongest first

### `secret?()` <a id="method-i-secret-3F"></a> <a id="secret?-instance_method"></a>
- **`@return`** [Boolean] whether the content holds a secret

### `stamp(now: Time.now)` <a id="method-i-stamp"></a> <a id="stamp-instance_method"></a>
- **`@param`** `now` [Time]
- **`@return`** [Hash] what warn mode writes under metadata.write_gate (String keys, labels only)

### `to_h()` <a id="method-i-to_h"></a> <a id="to_h-instance_method"></a>
- **`@return`** [Hash] { score:, reasons:, secrets:, signals:, capped: }
