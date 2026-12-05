# Class HTM::CLI::ErrorSuggestion <a id="class-HTM-CLI-ErrorSuggestion"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/cli/error_suggestion.rb |

A fix-it hint for a database error. It applies to a (downcased) error message
that contains every `all` substring, at least one `any` substring when any are
given, and none of the `none` substrings. A "{dbname}" token in its lines is
replaced with the database name.

## Constants
### `ALL` <a id="constant-ALL"></a> <a id="ALL-constant"></a>
Suggestions for database errors, most specific first

### `FALLBACK` <a id="constant-FALLBACK"></a> <a id="FALLBACK-constant"></a>
Shown when no suggestion applies

## Attributes
### `all` [R] <a id="attribute-i-all"></a> <a id="all-instance_method"></a>
Returns the value of attribute all
- **`@return`** [Object] the current value of all

### `any` [R] <a id="attribute-i-any"></a> <a id="any-instance_method"></a>
Returns the value of attribute any
- **`@return`** [Object] the current value of any

### `lines` [R] <a id="attribute-i-lines"></a> <a id="lines-instance_method"></a>
Returns the value of attribute lines
- **`@return`** [Object] the current value of lines

### `none` [R] <a id="attribute-i-none"></a> <a id="none-instance_method"></a>
Returns the value of attribute none
- **`@return`** [Object] the current value of none

## Public Class Methods
### `database_name(url_or_name)` <a id="method-c-database_name"></a> <a id="database_name-class_method"></a>
The database name in a connection URL, or the value itself when it is a name

### `for_error(message, database = ENV["HTM_DATABASE__URL"] || ENV.fetch("HTM_DATABASE__NAME", nil))` <a id="method-c-for_error"></a> <a id="for_error-class_method"></a>
The fix-it lines for a database error message, naming the configured database
(HTM_DATABASE__URL or HTM_DATABASE__NAME)
- **`@param`** `message` [String]
- **`@param`** `database` [String, nil] a database name or connection URL
- **`@return`** [Array<String>]

## Public Instance Methods
### `applies_to?(message)` <a id="method-i-applies_to-3F"></a> <a id="applies_to?-instance_method"></a>
- **`@return`** [Boolean]

### `initialize(lines:, all: [], any: [], none: [])` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@return`** [ErrorSuggestion] a new instance of ErrorSuggestion

### `lines_for(dbname)` <a id="method-i-lines_for"></a> <a id="lines_for-instance_method"></a>
Not documented.
