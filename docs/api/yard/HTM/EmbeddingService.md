# Class HTM::EmbeddingService <a id="class-HTM-EmbeddingService"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | [HTM::CircuitBreaker::Guarded](CircuitBreaker/Guarded.md) |
| **Defined in** | lib/htm/embedding_service.rb |

Embedding Service - Processes and validates vector embeddings

This service wraps the configured embedding generator and provides:
*   Response validation
*   Dimension handling (truncation to the column's dimension)
*   Error handling and logging
*   Storage formatting as a pgvector sparsevec literal
*   Circuit breaker protection for external LLM failures

The actual LLM call is delegated to HTM.configuration.embedding_generator

## Public Class Methods
### `circuit_breaker()` <a id="method-c-circuit_breaker"></a> <a id="circuit_breaker-class_method"></a>
- **`@return`** [HTM::CircuitBreaker] this service's circuit breaker

### `circuit_breaker_name()` <a id="method-c-circuit_breaker_name"></a> <a id="circuit_breaker_name-class_method"></a>
- **`@return`** [String] snake_case name of the extending class

### `failing_as(error, failure)` <a id="method-c-failing_as"></a> <a id="failing_as-class_method"></a>
Run the block, reporting whatever goes wrong in it as the service's own error:
an open circuit and `error` itself pass through, anything else is logged under
the service's name and raised as `error`
- **`@param`** `error` [Class] the service's error class, e.g. HTM::EntityError
- **`@param`** `failure` [String] what failed, e.g. "Entity extraction failed"
- **`@raise`** [HTM::CircuitBreakerOpenError, error]
- **`@return`** [Object] the block's value

### `format_for_storage(embedding)` <a id="method-c-format_for_storage"></a> <a id="format_for_storage-class_method"></a>
Format embedding for database storage
- **`@param`** `embedding` [Array<Float>] Embedding of at most max_dimension values
- **`@raise`** [HTM::EmbeddingError] If the embedding cannot be stored
- **`@return`** [String] pgvector sparsevec literal

### `generate(text)` <a id="method-c-generate"></a> <a id="generate-class_method"></a>
Generate embedding with validation and processing
- **`@param`** `text` [String] Text to embed
- **`@raise`** [CircuitBreakerOpenError] If circuit breaker is open
- **`@return`** [Hash] Processed embedding with metadata
{
  embedding: Array<Float>,           # Original embedding
  dimension: Integer,                # Original dimension
  storage_embedding: String          # Sparsevec literal for database storage
}

### `max_dimension()` <a id="method-c-max_dimension"></a> <a id="max_dimension-class_method"></a>
Maximum embedding dimension: the configured limit, capped at the declared
dimension of the nodes.embedding sparsevec column
- **`@return`** [Integer]

### `reset_circuit_breaker!()` <a id="method-c-reset_circuit_breaker-21"></a> <a id="reset_circuit_breaker!-class_method"></a>
Reset the circuit breaker (useful for testing)
- **`@return`** [void]

### `truncate_embedding(embedding)` <a id="method-c-truncate_embedding"></a> <a id="truncate_embedding-class_method"></a>
Truncate embedding to max_dimension, logging when values are dropped
- **`@param`** `embedding` [Array<Float>] Original embedding
- **`@return`** [Array<Float>] Embedding of at most max_dimension values

### `validate_embedding!(embedding)` <a id="method-c-validate_embedding-21"></a> <a id="validate_embedding!-class_method"></a>
Validate embedding response format
- **`@param`** `embedding` [Object] Raw embedding from generator
- **`@raise`** [HTM::EmbeddingError] if invalid
