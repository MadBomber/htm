# Class HTM::Admin::EntityCommands::Console <a id="class-HTM-Admin-EntityCommands-Console"></a>

|  |  |
| --- | --- |
| **Inherits** | Admin::Console |
| **Defined in** | lib/htm/admin/entity_commands.rb |

The entity commands that ask before they change anything

**`@example`**
```ruby
HTM::Admin::EntityCommands::Console.new(input: StringIO.new("yes\n")).rebuild
```

## Public Instance Methods
### `rebuild()` <a id="method-i-rebuild"></a> <a id="rebuild-instance_method"></a>
Extract entities again for every non-proposition node, replacing the mentions
stored now (hand-linked ones included); propositions inherit again from their
sources
- **`@return`** [Hash, nil] { ok:, failed: }, nil when aborted
