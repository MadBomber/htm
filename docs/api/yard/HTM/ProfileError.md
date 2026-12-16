# Class HTM::ProfileError <a id="class-HTM-ProfileError"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::ValidationError](ValidationError.md) |
| **Defined in** | lib/htm/errors.rb |

Raised when a write to an entity's profile breaks one of its rules

Common causes:
*   The profile is full (profile.max_entries)
*   The content is longer than profile.max_entry_length
*   A kind that is not identity, attribute, relationship or instruction
*   An instruction that cites no source node
*   A source that is not an active node

The message says what is wrong and what the limit is, so a robot that
maintains a profile can correct itself; #reason is the same as a Symbol.

- **`@see`** `HTM::Profile::Rules`

**`@example`**
```ruby
begin
  htm.profile_add("Maria Okafor", kind: :instruction, content: "Use metric units")
rescue HTM::ProfileError => e
  e.reason   # => :instruction_without_source
  e.message  # => "an instruction is recorded only when it was explicitly given: cite ..."
end
```

## Attributes
### `reason` [R] <a id="attribute-i-reason"></a> <a id="reason-instance_method"></a>
- **`@return`** [Symbol, nil] :unknown_kind, :blank_content, :content_too_long, :profile_full,
:duplicate, :invalid_source, :unknown_source or :instruction_without_source

## Public Instance Methods
### `initialize(message = 'Profile write rejected', reason: nil)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `message` [String]
- **`@param`** `reason` [Symbol, nil]
- **`@return`** [ProfileError] a new instance of ProfileError
