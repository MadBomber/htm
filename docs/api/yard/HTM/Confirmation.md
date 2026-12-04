# Class HTM::Confirmation <a id="class-HTM-Confirmation"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/request_options.rb |

A caller's confirmation of a destructive operation. Only the Symbol :confirmed
confirms; anything else (nil, false, true, "confirmed") does not.

## Attributes
### `value` [R] <a id="attribute-i-value"></a> <a id="value-instance_method"></a>
Returns the value of attribute value
- **`@return`** [Object] the current value of value

## Public Instance Methods
### `confirmed?()` <a id="method-i-confirmed-3F"></a> <a id="confirmed?-instance_method"></a>
- **`@return`** [Boolean] true when value is :confirmed

### `require!(message)` <a id="method-i-require-21"></a> <a id="require!-instance_method"></a>
- **`@param`** `message` [String] Error message when not confirmed
- **`@raise`** [ArgumentError] unless confirmed
