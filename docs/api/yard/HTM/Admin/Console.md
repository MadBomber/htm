# Class HTM::Admin::Console <a id="class-HTM-Admin-Console"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/admin.rb |

The terminal an admin command talks to: the command reports to `out` and reads
confirmations from `input`. Each command module subclasses it with the
commands that print, so a test runs one against StringIOs.

**`@example`**
```ruby
HTM::Admin::TagCommands::Console.new(out: StringIO.new).tree("ai")
```

## Attributes
### `input` [R] <a id="attribute-i-input"></a> <a id="input-instance_method"></a>
- **`@return`** [IO] where confirmations are read from

### `out` [R] <a id="attribute-i-out"></a> <a id="out-instance_method"></a>
- **`@return`** [IO] where the command's report goes

## Public Instance Methods
### `aborted()` <a id="method-i-aborted"></a> <a id="aborted-instance_method"></a>
- **`@return`** [nil] after reporting an aborted command

### `cancelled()` <a id="method-i-cancelled"></a> <a id="cancelled-instance_method"></a>
- **`@return`** [nil] after reporting a cancelled command

### `confirmed?(prompt)` <a id="method-i-confirmed-3F"></a> <a id="confirmed?-instance_method"></a>
- **`@return`** [Boolean] true with assume_yes, else whether the answer to +prompt+ is "yes"

### `each_with_progress(dataset, title)` <a id="method-i-each_with_progress"></a> <a id="each_with_progress-instance_method"></a>
Admin.each_with_progress, reporting to `out`

### `heading(title, width = 50)` <a id="method-i-heading"></a> <a id="heading-instance_method"></a>
Print `title` on a line of its own, underlined with `width` "="

### `initialize(out: $stdout, input: $stdin, assume_yes: nil)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `out` [IO]
- **`@param`** `input` [IO]
- **`@param`** `assume_yes` [Boolean, nil] answer every confirmation "yes" (a --yes flag)
- **`@return`** [Console] a new instance of Console

### `print_counts(title, counts)` <a id="method-i-print_counts"></a> <a id="print_counts-instance_method"></a>
Print `title` and one line per entry of `counts` (see Admin.print_counts)

### `proceed?()` <a id="method-i-proceed-3F"></a> <a id="proceed?-instance_method"></a>
- **`@return`** [Boolean] whether the user typed "yes" to go ahead

### `say(line)` <a id="method-i-say"></a> <a id="say-instance_method"></a>
- **`@return`** [nil] after writing +line+
