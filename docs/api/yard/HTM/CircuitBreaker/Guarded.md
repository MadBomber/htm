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

### `reset_circuit_breaker!()` <a id="method-i-reset_circuit_breaker-21"></a> <a id="reset_circuit_breaker!-instance_method"></a>
Reset the circuit breaker (useful for testing)
- **`@return`** [void]
