# Class HTM::EntityError <a id="class-HTM-EntityError"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::Error](Error.md) |
| **Defined in** | lib/htm/errors.rb |

Raised when entity extraction or an entity operation fails

Common causes:
*   LLM provider API errors
*   An entity response that is not JSON
*   An entity type that is not configured (entity.types, entity.custom_types)
*   Merging an entity into itself

Note: This error is distinct from CircuitBreakerOpenError. EntityError
indicates a single failure, while CircuitBreakerOpenError indicates repeated
failures have triggered protective circuit breaking.
