# Module HTM::WriteGate::Secrets <a id="module-HTM-WriteGate-Secrets"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/write_gate/secrets.rb |

Secrets in content, by label. Only specific, well-known shapes: a provider's
key prefix, a token format, a private key block, a connection string with a
password. There is no "long random string" rule, because a hash, a UUID or a
base64 image would trip it.

Only the label of a match ever leaves this module, never the match.

**`@example`**
```ruby
HTM::WriteGate::Secrets.labels(text)  # => ["aws_access_key"]
```

## Constants
### `CONNECTION_PATTERN` <a id="constant-CONNECTION_PATTERN"></a> <a id="CONNECTION_PATTERN-constant"></a>
scheme://user:password@host, capturing the user and the password

### `CONNECTION_STRING` <a id="constant-CONNECTION_STRING"></a> <a id="CONNECTION_STRING-constant"></a>
The label of a URL that carries a password

### `LABELS` <a id="constant-LABELS"></a> <a id="LABELS-constant"></a>
Every label this module can report

### `PATTERNS` <a id="constant-PATTERNS"></a> <a id="PATTERNS-constant"></a>
label => the shape of that secret

### `PLACEHOLDER` <a id="constant-PLACEHOLDER"></a> <a id="PLACEHOLDER-constant"></a>
Passwords that documentation writes in place of a real one

## Public Class Methods
### `connection_password?(text)` <a id="method-c-connection_password-3F"></a> <a id="connection_password?-class_method"></a>
- **`@param`** `text` [String]
- **`@return`** [Boolean] whether a URL in the text carries a password that is not a
placeholder, nor the user name again (postgres:postgres, guest:guest)

### `labels(text)` <a id="method-c-labels"></a> <a id="labels-class_method"></a>
- **`@param`** `text` [String]
- **`@return`** [Array<String>] the labels of the secrets found, in LABELS order; never the secrets

### `placeholder?(password)` <a id="method-c-placeholder-3F"></a> <a id="placeholder?-class_method"></a>
- **`@param`** `password` [String] the password part of a URL
- **`@return`** [Boolean] whether it stands in for a password ("password", "devpassword", "<secret>", "${DB_PASS}")
