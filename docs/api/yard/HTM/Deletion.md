# Class HTM::Deletion <a id="class-HTM-Deletion"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/request_options.rb |

How HTM#forget and HTM#forget_content remove a node: soft (recoverable) by
default, or permanently with soft: false and confirm: :confirmed.

## Attributes
### `confirm` [R] <a id="attribute-i-confirm"></a> <a id="confirm-instance_method"></a>
Returns the value of attribute confirm
- **`@return`** [Object] the current value of confirm

### `soft` [R] <a id="attribute-i-soft"></a> <a id="soft-instance_method"></a>
Returns the value of attribute soft
- **`@return`** [Object] the current value of soft

## Public Class Methods
### `build(soft:, confirm:)` <a id="method-c-build"></a> <a id="build-class_method"></a>
- **`@param`** `soft` [Boolean] Soft (recoverable) delete when true
- **`@param`** `confirm` [Symbol, nil] :confirmed to allow a permanent delete
- **`@raise`** [ArgumentError] for a permanent deletion without confirm: :confirmed
- **`@return`** [Deletion]

## Public Instance Methods
### `authorize!()` <a id="method-i-authorize-21"></a> <a id="authorize!-instance_method"></a>
- **`@raise`** [ArgumentError] for a permanent deletion without confirm: :confirmed

### `permanent?()` <a id="method-i-permanent-3F"></a> <a id="permanent?-instance_method"></a>
- **`@return`** [Boolean] true for a permanent deletion
