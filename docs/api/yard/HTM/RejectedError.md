# Class HTM::RejectedError <a id="class-HTM-RejectedError"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::ValidationError](ValidationError.md) |
| **Defined in** | lib/htm/errors.rb |

Raised when the write gate refuses content (write_gate.mode: strict)

Common causes:
*   Terminal output, a stack trace, a bare "ok", a long dump
*   A secret: an API key, a token, a private key, a URL with a password
*   A match of one of write_gate.ignore_patterns

The message, the reasons and the labels never contain the secret itself, so
the error is safe to log or to hand back to a robot.

- **`@see`** `HTM::WriteGate`

**`@example`**
```ruby
begin
  htm.remember(text)
rescue HTM::RejectedError => e
  e.reasons  # => ["contains a secret (aws_access_key)"]
  e.secrets  # => ["aws_access_key"]
end
```

## Attributes
### `reasons` [R] <a id="attribute-i-reasons"></a> <a id="reasons-instance_method"></a>
- **`@return`** [Array<String>] why the content was refused

### `score` [R] <a id="attribute-i-score"></a> <a id="score-instance_method"></a>
- **`@return`** [Float, nil] the noise score, 0.0 to 1.0

### `secrets` [R] <a id="attribute-i-secrets"></a> <a id="secrets-instance_method"></a>
- **`@return`** [Array<String>] labels of the secrets found (never the secrets)

## Public Instance Methods
### `initialize(message = 'Content rejected by the write gate', reasons: [], secrets: [], score: nil)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `message` [String]
- **`@param`** `reasons` [Array<String>]
- **`@param`** `secrets` [Array<String>] labels
- **`@param`** `score` [Float, nil]
- **`@return`** [RejectedError] a new instance of RejectedError
