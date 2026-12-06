# Module HTM::EntityText <a id="module-HTM-EntityText"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/entity_text.rb |

Entity Text - the string work behind entities: how names and types are
normalized, and where a name appears in a text. Pure functions; no database,
no LLM.

**`@example`**
```ruby
HTM::EntityText.normalize_name("  Alice \n Chen ")     # => "Alice Chen"
HTM::EntityText.normalize_type("Work of Art")          # => "work_of_art"
HTM::EntityText.locate("Dr. Chen moved.", "dr. chen")  # => { start_offset: 0, end_offset: 8 }
HTM::EntityText.generic_reference?("the company")       # => true
```

## Constants
### `DETERMINERS` <a id="constant-DETERMINERS"></a> <a id="DETERMINERS-constant"></a>
Words that may come before a generic noun ("the company", "our team")

### `GENERIC_NOUNS` <a id="constant-GENERIC_NOUNS"></a> <a id="GENERIC_NOUNS-constant"></a>
Nouns that name a kind of entity, not one entity

### `NOWHERE` <a id="constant-NOWHERE"></a> <a id="NOWHERE-constant"></a>
What .locate returns when the text is not found

### `PRONOUNS` <a id="constant-PRONOUNS"></a> <a id="PRONOUNS-constant"></a>
Words that stand in for a name without being one

### `SPACELESS` <a id="constant-SPACELESS"></a> <a id="SPACELESS-constant"></a>
Scripts written without spaces between words: a name in one of them is not set
off from the words around it

## Public Class Methods
### `cluster_spans(text)` <a id="method-c-cluster_spans"></a> <a id="cluster_spans-class_method"></a>
For each character of the composed (NFC) form of a text, where the grapheme
cluster it came from starts and ends in the text
- **`@param`** `text` [String]
- **`@return`** [Array<Array(Integer, Integer)>] one [start, end (exclusive)] per composed character

### `dashes()` <a id="method-c-dashes"></a> <a id="dashes-class_method"></a>
Characters written for a hyphen: hyphen, non-breaking hyphen, figure dash, en
dash, minus sign, small and fullwidth hyphen-minus. A name stores each as "-",
and "-" in a name matches any of them in a text, so "scRNA-seq" and "scRNA" +
U+2011 + "seq" are one name.
- **`@return`** [String]

### `find_name(text, names)` <a id="method-c-find_name"></a> <a id="find_name-class_method"></a>
The first place any of the names appears in a text as a whole word, whatever
the case; longer names are tried first, so "Alice Chen" wins over "Chen"
- **`@param`** `text` [String, nil]
- **`@param`** `names` [Array<String>]
- **`@return`** [Hash, nil] { surface_text:, start_offset:, end_offset: } with
the name as the text writes it (normalized); nil when none appears

### `generic_reference?(text)` <a id="method-c-generic_reference-3F"></a> <a id="generic_reference?-class_method"></a>
Is the text a pronoun or a bare generic reference ("she", "they", "the
company", "our team", "team") instead of a name? Such a text says nothing
about which entity is meant, and as an alias it would match almost any query.
Case and the punctuation around it are ignored; any further word makes it a
name ("The Team Company").
- **`@param`** `text` [#to_s]
- **`@return`** [Boolean]

### `locate(content, text)` <a id="method-c-locate"></a> <a id="locate-class_method"></a>
Where a surface text first appears in a content: as a whole word, whatever the
case, the Unicode normalization form and the spacing of its words (see
.surface_pattern)
- **`@param`** `content` [String, nil]
- **`@param`** `text` [String]
- **`@return`** [Hash] { start_offset:, end_offset: } in characters of the
content as given, end exclusive; both nil when the text is not found

### `normalize_name(name)` <a id="method-c-normalize_name"></a> <a id="normalize_name-class_method"></a>
A name as entities store and compare it: Unicode NFC, every hyphen written as
"-" (see .dashes), runs of whitespace collapsed to one space, no leading or
trailing space
- **`@param`** `name` [#to_s]
- **`@return`** [String]

### `normalize_type(type)` <a id="method-c-normalize_type"></a> <a id="normalize_type-class_method"></a>
A type as entities store it: lowercase, words joined by "_"
- **`@param`** `type` [#to_s] e.g. :person, "Work of Art"
- **`@return`** [String] e.g. "person", "work_of_art"

### `occurrence(content, text)` <a id="method-c-occurrence"></a> <a id="occurrence-class_method"></a>
The first whole-word occurrence of a surface text in a content. Both are
compared composed (NFC), so "é" matches "e" followed by a combining accent;
the offsets are those of the content as given.
- **`@param`** `content` [String, nil]
- **`@param`** `text` [String]
- **`@return`** [Hash, nil] { surface_text:, start_offset:, end_offset: } with
the text as the content writes it (normalized); nil when it is not there

### `original_span(original, start, finish)` <a id="method-c-original_span"></a> <a id="original_span-class_method"></a>
The characters of a content that its composed (NFC) characters start...finish
were made from. Composition never crosses a grapheme cluster, so each cluster
is composed on its own and counted.
- **`@param`** `original` [String] the content as given
- **`@param`** `start` [Integer] first character, in the composed content
- **`@param`** `finish` [Integer] end (exclusive), in the composed content
- **`@return`** [Array(Integer, Integer)] start and end (exclusive) in +original+

### `spaceless?(character)` <a id="method-c-spaceless-3F"></a> <a id="spaceless?-class_method"></a>
Is the character of a script written without spaces between words?
- **`@param`** `character` [String, nil]
- **`@return`** [Boolean]

### `surface_pattern(text)` <a id="method-c-surface_pattern"></a> <a id="surface_pattern-class_method"></a>
A pattern matching a surface text as whole words: case is ignored, any Unicode
whitespace (a no-break space too) separates its words, a hyphen matches any
character written for one (.dashes), and it may not sit inside a longer word
or number. An end of the text in a script written without spaces (SPACELESS)
needs no such boundary, and a neighbour in such a script is none: "田中" is
found in "田中さんは東京に行った".
- **`@param`** `text` [String]
- **`@return`** [Regexp] for a composed (NFC) content
