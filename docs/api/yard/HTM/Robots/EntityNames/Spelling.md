# Module HTM::Robots::EntityNames::Spelling <a id="module-HTM-Robots-EntityNames-Spelling"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/robots/entity_names.rb |

How a name is spelled, apart from its letters and digits

## Constants
### `SILENT` <a id="constant-SILENT"></a> <a id="SILENT-constant"></a>
Punctuation a spelling may differ in: apostrophes and the periods after a
letter or digit vanish ("A.C.M.E.", "Inc."), commas and hyphens count as
spaces

### `SPACING` <a id="constant-SPACING"></a> <a id="SPACING-constant"></a>
Not documented.

### `SYMBOL` <a id="constant-SYMBOL"></a> <a id="SYMBOL-constant"></a>
Every other character that is not a letter, a digit or a mark, and a period
that starts a word (".NET")
