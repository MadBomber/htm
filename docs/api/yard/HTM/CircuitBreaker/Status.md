# Class HTM::CircuitBreaker::Status <a id="class-HTM-CircuitBreaker-Status"></a>

|  |  |
| --- | --- |
| **Inherits** | Struct |
| **Defined in** | lib/htm/circuit_breaker.rb |

Mutable state of one circuit: its position plus the counters that move it

## Attributes
### `failure_count` [RW] <a id="attribute-i-failure_count"></a> <a id="failure_count-instance_method"></a>
Returns the value of attribute failure_count
- **`@return`** [Object] the current value of failure_count

### `last_failure_time` [RW] <a id="attribute-i-last_failure_time"></a> <a id="last_failure_time-instance_method"></a>
Returns the value of attribute last_failure_time
- **`@return`** [Object] the current value of last_failure_time

### `state` [RW] <a id="attribute-i-state"></a> <a id="state-instance_method"></a>
Returns the value of attribute state
- **`@return`** [Object] the current value of state

### `success_count` [RW] <a id="attribute-i-success_count"></a> <a id="success_count-instance_method"></a>
Returns the value of attribute success_count
- **`@return`** [Object] the current value of success_count

## Public Class Methods
### `closed()` <a id="method-c-closed"></a> <a id="closed-class_method"></a>
- **`@return`** [Status] a fresh closed circuit with no history

## Public Instance Methods
### `in?(position)` <a id="method-i-in-3F"></a> <a id="in?-instance_method"></a>
- **`@return`** [Boolean] whether the circuit is in the given state

### `success_closes?(needed)` <a id="method-i-success_closes-3F"></a> <a id="success_closes?-instance_method"></a>
Count a success while half-open; close the circuit once enough succeed
- **`@param`** `needed` [Integer] successes required to close the circuit
- **`@return`** [Boolean] true when this success closed the circuit

### `tally_failure()` <a id="method-i-tally_failure"></a> <a id="tally_failure-instance_method"></a>
Count one failure
- **`@return`** [Integer] the new failure count
