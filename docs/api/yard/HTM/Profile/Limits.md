# Class HTM::Profile::Limits <a id="class-HTM-Profile-Limits"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/profile.rb |

The limits a profile is held to

## Attributes
### `max_entries` [R] <a id="attribute-i-max_entries"></a> <a id="max_entries-instance_method"></a>
Returns the value of attribute max_entries
- **`@return`** [Object] the current value of max_entries

### `max_entry_length` [R] <a id="attribute-i-max_entry_length"></a> <a id="max_entry_length-instance_method"></a>
Returns the value of attribute max_entry_length
- **`@return`** [Object] the current value of max_entry_length

## Public Class Methods
### `current(config = HTM.config)` <a id="method-c-current"></a> <a id="current-class_method"></a>
- **`@param`** `config` [HTM::Config]
- **`@return`** [Limits] profile.max_entries and profile.max_entry_length
