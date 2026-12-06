# Module HTM::EntityLookup::Phrases <a id="module-HTM-EntityLookup-Phrases"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/entity_lookup.rb |

Reads a text (a search query) for the names it may hold: the phrases a name or
alias must equal, and whether a short name is really meant

## Constants
### `EDGES` <a id="constant-EDGES"></a> <a id="EDGES-constant"></a>
What surrounds a name in running text: punctuation and a possessive ending

### `MAX_PHRASE_WORDS` <a id="constant-MAX_PHRASE_WORDS"></a> <a id="MAX_PHRASE_WORDS-constant"></a>
Longest name, in words, looked for in a text

### `MAX_QUERY_WORDS` <a id="constant-MAX_QUERY_WORDS"></a> <a id="MAX_QUERY_WORDS-constant"></a>
Words of a text that are read

### `SENTENCE_EDGES` <a id="constant-SENTENCE_EDGES"></a> <a id="SENTENCE_EDGES-constant"></a>
What surrounds a word in a sentence without being part of a name: quotes and
brackets before it, a possessive ending and sentence punctuation after it.
Unlike EDGES it leaves "C++" and "C#" whole.

### `SHORT_NAME` <a id="constant-SHORT_NAME"></a> <a id="SHORT_NAME-constant"></a>
A name shorter than this, in one word, is matched only as written ("Go" is not
the verb "go")

## Public Class Methods
### `as_written?(text, label)` <a id="method-c-as_written-3F"></a> <a id="as_written?-class_method"></a>
Whether a text names `label` closely enough. A name of several words, or of
SHORT_NAME characters or more, is named whatever the case. A shorter one-word
name ("Go", "C", "IBM") must stand in the text as a word of its own in exactly
that case, so "where did we go" does not name "Go" and "C++" does not name
"C". Names in a script without spaces or case are exempt.
- **`@param`** `text` [String] the text, normalized
- **`@param`** `label` [String] a name or alias a phrase of the text equals, case ignored
- **`@return`** [Boolean]

### `of(text)` <a id="method-c-of"></a> <a id="of-class_method"></a>
What a name or alias must equal, case ignored, to be named by a text: every
run of up to MAX_PHRASE_WORDS consecutive words, as written and without the
punctuation around it, and every short piece of a run in a script written
without spaces (Grams.of)
- **`@param`** `text` [String, nil]
- **`@return`** [Array<String>] distinct

### `word_runs(words)` <a id="method-c-word_runs"></a> <a id="word_runs-class_method"></a>
- **`@param`** `words` [Array<String>]
- **`@return`** [Array<String>] every run of 1 to MAX_PHRASE_WORDS consecutive words, joined by a space
