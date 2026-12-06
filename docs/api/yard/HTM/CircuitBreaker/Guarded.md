# Module HTM::CircuitBreaker::Guarded <a id="module-HTM-CircuitBreaker-Guarded"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/circuit_breaker.rb |

Gives a service class one lazily built, thread-safe circuit breaker

The breaker is named after the class (EmbeddingService ->
"embedding_service").

**`@example`**
```ruby
class TagService
  extend HTM::CircuitBreaker::Guarded
end
TagService.circuit_breaker.call { llm_request }
```

## Public Instance Methods
### `circuit_breaker()` <a id="method-i-circuit_breaker"></a> <a id="circuit_breaker-instance_method"></a>
- **`@return`** [HTM::CircuitBreaker] this service's circuit breaker

### `circuit_breaker_name()` <a id="method-i-circuit_breaker_name"></a> <a id="circuit_breaker_name-instance_method"></a>
- **`@return`** [String] snake_case name of the extending class

### `failing_as(error, failure)` <a id="method-i-failing_as"></a> <a id="failing_as-instance_method"></a>
Run the block, reporting whatever goes wrong in it as the service's own error:
an open circuit and `error` itself pass through, anything else is logged under
the service's name and raised as `error`
- **`@param`** `error` [Class] the service's error class, e.g. HTM::EntityError
- **`@param`** `failure` [String] what failed, e.g. "Entity extraction failed"
- **`@raise`** [HTM::CircuitBreakerOpenError, error]
- **`@return`** [Object] the block's value

### `reset_circuit_breaker!()` <a id="method-i-reset_circuit_breaker-21"></a> <a id="reset_circuit_breaker!-instance_method"></a>
Reset the circuit breaker (useful for testing)
- **`@return`** [void]
