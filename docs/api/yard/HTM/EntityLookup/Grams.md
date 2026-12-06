# Module HTM::EntityLookup::Grams <a id="module-HTM-EntityLookup-Grams"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/entity_lookup.rb |

Cuts the parts of a text in scripts written without spaces into the pieces
that may be names: nothing sets a name off there

## Constants
### `MAX_GRAM` <a id="constant-MAX_GRAM"></a> <a id="MAX_GRAM-constant"></a>
Longest name, in characters, looked for inside a run

### `MAX_GRAM_CHARS` <a id="constant-MAX_GRAM_CHARS"></a> <a id="MAX_GRAM_CHARS-constant"></a>
Characters of such runs that are read

### `SPACELESS_RUN` <a id="constant-SPACELESS_RUN"></a> <a id="SPACELESS_RUN-constant"></a>
A run of characters of such scripts (HTM::EntityText::SPACELESS)

## Public Class Methods
### `of(text)` <a id="method-c-of"></a> <a id="of-class_method"></a>
Every piece of 1 to MAX_GRAM consecutive characters of the text's runs in
scripts written without spaces. Reads MAX_GRAM_CHARS characters of such runs
at most.
- **`@param`** `text` [String, nil]
- **`@return`** [Array<String>] distinct

### `pieces(run)` <a id="method-c-pieces"></a> <a id="pieces-class_method"></a>
- **`@param`** `run` [String]
- **`@return`** [Array<String>] every piece of 1 to MAX_GRAM consecutive characters of the run
