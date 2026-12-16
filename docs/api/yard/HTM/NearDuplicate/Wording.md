# Module HTM::NearDuplicate::Wording <a id="module-HTM-NearDuplicate-Wording"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/near_duplicate.rb |

The lexical side of the merge: which of two texts is richer, and whether they
differ where an embedding hardly notices

## Constants
### `CALENDAR` <a id="constant-CALENDAR"></a> <a id="CALENDAR-constant"></a>
Not documented.

### `NEGATIONS` <a id="constant-NEGATIONS"></a> <a id="NEGATIONS-constant"></a>
Not documented.

### `NUMBER` <a id="constant-NUMBER"></a> <a id="NUMBER-constant"></a>
Not documented.

### `WORD` <a id="constant-WORD"></a> <a id="WORD-constant"></a>
Not documented.

## Public Class Methods
### `conflict?(text, other)` <a id="method-c-conflict-3F"></a> <a id="conflict?-class_method"></a>
Whether the texts differ in their critical terms ("PostgreSQL 16" and
"PostgreSQL 17", "on Tuesday" and "on Thursday", "is" and "is not")
- **`@param`** `text` [String]
- **`@param`** `other` [String]
- **`@return`** [Boolean]

### `critical_terms(text)` <a id="method-c-critical_terms"></a> <a id="critical_terms-class_method"></a>
The parts of `text` two near-identical sentences may differ in while saying
different things: numbers, negations and weekday or month names
- **`@param`** `text` [String]
- **`@return`** [Array<String>] sorted, distinct

### `distinct_words(text)` <a id="method-c-distinct_words"></a> <a id="distinct_words-class_method"></a>
- **`@param`** `text` [String]
- **`@return`** [Array<String>] the distinct words of +text+, lower case

### `richer_first(nodes)` <a id="method-c-richer_first"></a> <a id="richer_first-class_method"></a>
The nodes, the one to keep first: the richer text (see .richness), then the
older node (created_at, then id)
- **`@param`** `nodes` [Array<#content, #created_at, #id>]
- **`@return`** [Array] the same nodes, survivor first

### `richness(text)` <a id="method-c-richness"></a> <a id="richness-class_method"></a>
How much `text` says, for comparing two texts: more distinct words first, then
more characters
- **`@param`** `text` [String]
- **`@return`** [Array(Integer, Integer)]
