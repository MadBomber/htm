# Class HTM::Profile::Context::Block <a id="class-HTM-Profile-Context-Block"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/profile/context.rb |

The text, what it costs, and how many entries it shows and leaves out

## Attributes
### `dropped` [R] <a id="attribute-i-dropped"></a> <a id="dropped-instance_method"></a>
Returns the value of attribute dropped
- **`@return`** [Object] the current value of dropped

### `shown` [R] <a id="attribute-i-shown"></a> <a id="shown-instance_method"></a>
Returns the value of attribute shown
- **`@return`** [Object] the current value of shown

### `text` [R] <a id="attribute-i-text"></a> <a id="text-instance_method"></a>
Returns the value of attribute text
- **`@return`** [Object] the current value of text

### `token_count` [R] <a id="attribute-i-token_count"></a> <a id="token_count-instance_method"></a>
Returns the value of attribute token_count
- **`@return`** [Object] the current value of token_count

## Public Instance Methods
### `ahead_of(max_tokens)` <a id="method-i-ahead_of"></a> <a id="ahead_of-instance_method"></a>
The block, then what fits the rest of the budget. A block cut to fit the
budget is the whole context.
- **`@param`** `max_tokens` [Integer] the budget of the block and what follows it
- **`@return`** [String]
- **`@yieldparam`** `remaining` [Integer] tokens left after the block
- **`@yieldreturn`** [String] what follows the block

### `empty?()` <a id="method-i-empty-3F"></a> <a id="empty?-instance_method"></a>
- **`@return`** [Boolean] whether there is nothing to show
