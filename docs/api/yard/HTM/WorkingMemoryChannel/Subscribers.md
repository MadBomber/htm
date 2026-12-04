# Class HTM::WorkingMemoryChannel::Subscribers <a id="class-HTM-WorkingMemoryChannel-Subscribers"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/working_memory_channel.rb |

Thread-safe registry of change callbacks. Decodes each notification payload,
counts it, and passes it to every registered callback.

## Attributes
### `received` [R] <a id="attribute-i-received"></a> <a id="received-instance_method"></a>
Number of notifications dispatched so far
- **`@return`** [Integer]

## Public Instance Methods
### `add(callback)` <a id="method-i-add"></a> <a id="add-instance_method"></a>
Registers a callback for (event, node_id, robot_id)
- **`@return`** [void]

### `dispatch(payload)` <a id="method-i-dispatch"></a> <a id="dispatch-instance_method"></a>
Decodes a JSON notification payload and calls every callback with it. Logs and
ignores a payload that is not valid JSON.
- **`@param`** `payload` [String] JSON payload from pg_notify
- **`@return`** [void]

### `initialize()` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@return`** [Subscribers] a new instance of Subscribers
