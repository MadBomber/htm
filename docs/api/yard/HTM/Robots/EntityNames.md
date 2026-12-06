# Module HTM::Robots::EntityNames <a id="module-HTM-Robots-EntityNames"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/robots/entity_names.rb |

Tells, from two entity names alone, whether they obviously name the same
thing. The entity curator merges such pairs without asking an LLM; everything
else goes to a robot. No database, no LLM.

The rules are few and strict on purpose: a pair no rule matches is only sent
to a robot, while a pair a rule matches is merged unseen.

**`@example`**
```ruby
HTM::Robots::EntityNames.obvious_rule('Dr. Alice Chen', 'Alice Chen', type: 'person')   # => :honorific
HTM::Robots::EntityNames.obvious_rule('Acme Corp', 'Acme', type: 'organization')        # => :legal_suffix
HTM::Robots::EntityNames.obvious_rule('Alice Chen', 'Alice Chan', type: 'person')       # => nil
```

## Constants
### `HONORIFICS` <a id="constant-HONORIFICS"></a> <a id="HONORIFICS-constant"></a>
Titles that may come before a person's name

### `IGNORED` <a id="constant-IGNORED"></a> <a id="IGNORED-constant"></a>
What a name is compared without when looking for duplicates, by entity type: a
person's leading titles, the legal form that ends an organization's name.
POSIX regular expressions for a folded name, read alike by Ruby and PostgreSQL
(the entity curator's SQL).

### `LEGAL_FORMS` <a id="constant-LEGAL_FORMS"></a> <a id="LEGAL_FORMS-constant"></a>
Words that end an organization's name with its legal form, each with the one
spelling its variants are compared as

### `RULES` <a id="constant-RULES"></a> <a id="RULES-constant"></a>
The rules, tried in order, each with the Pair predicate it asks

### `RULE_TYPES` <a id="constant-RULE_TYPES"></a> <a id="RULE_TYPES-constant"></a>
The one entity type a rule applies to; a rule not listed applies to every type

## Public Class Methods
### `bare_words(name, type:)` <a id="method-c-bare_words"></a> <a id="bare_words-class_method"></a>
The words two names of one type are compared by when looking for duplicates:
the folded name without what IGNORED lists for the type
- **`@param`** `name` [String]
- **`@param`** `type` [String, Symbol] the entity type
- **`@return`** [Array<String>]

### `contained?(first, second, type:)` <a id="method-c-contained-3F"></a> <a id="contained?-class_method"></a>
Whether one name is contained in the other: they share a whole word and the
words of one are all words or initials of the other ("Dr. Chen" and "A. Chen"
in "Alice Chen", "Acme" in "Acme Inc"). Such a pair may be one entity; it is
not obviously one.
- **`@param`** `first` [String]
- **`@param`** `second` [String]
- **`@param`** `type` [String, Symbol] the entity type both have
- **`@return`** [Boolean]

### `covers?(outer, inner)` <a id="method-c-covers-3F"></a> <a id="covers?-class_method"></a>
Whether every word of `inner` is a word of `outer` or, when it is a single
letter, the initial of one
- **`@param`** `outer` [Array<String>]
- **`@param`** `inner` [Array<String>]
- **`@return`** [Boolean]

### `families_conflict?(mine, others, type:)` <a id="method-c-families_conflict-3F"></a> <a id="families_conflict?-class_method"></a>
Whether any name of one entity's family conflicts with any name of another's
(see Pair#conflict?). Merging the two would make one entity of names the rules
keep apart: "Acme Inc" and "Acme Ltd" are each "Acme", but not each other.
- **`@param`** `mine` [Array<String>] every name and alias of one entity and of what was merged into it
- **`@param`** `others` [Array<String>] the same for the other entity
- **`@param`** `type` [String, Symbol] the entity type both have
- **`@return`** [Boolean]

### `fold(name)` <a id="method-c-fold"></a> <a id="fold-class_method"></a>
A name without case and punctuation: periods and apostrophes vanish
("A.C.M.E." is "acme"), any other punctuation separates words
- **`@param`** `name` [String]
- **`@return`** [String]

### `obvious_rule(first, second, type:)` <a id="method-c-obvious_rule"></a> <a id="obvious_rule-class_method"></a>
The rule by which two names of one entity type are obviously the same
- **`@param`** `first` [String]
- **`@param`** `second` [String]
- **`@param`** `type` [String, Symbol] the entity type both have
- **`@return`** [Symbol, nil] :spelling, :honorific or :legal_suffix; nil when no rule matches

### `organization(name)` <a id="method-c-organization"></a> <a id="organization-class_method"></a>
An organization's name split from its legal form
- **`@param`** `name` [String]
- **`@return`** [Array(Array<String>, String)] the name's words, and the
legal form's one spelling (nil when the name does not end in one)

### `spelling(name)` <a id="method-c-spelling"></a> <a id="spelling-class_method"></a>
A name as its spelling is compared: without case, apostrophes and the periods
of abbreviations, with commas, hyphens and runs of whitespace as one space.
Every other symbol stays.
- **`@param`** `name` [String]
- **`@return`** [String]

### `symbols(name)` <a id="method-c-symbols"></a> <a id="symbols-class_method"></a>
The symbols of a name that its spelling keeps ("+", "#", "&", "*", "!", ...),
in order
- **`@param`** `name` [String]
- **`@return`** [Array<String>]

### `titled(name)` <a id="method-c-titled"></a> <a id="titled-class_method"></a>
A person's name split into its leading titles and the rest
- **`@param`** `name` [String]
- **`@return`** [Array(Array<String>, Array<String>)] the titles, then the other words

### `without_honorifics(name)` <a id="method-c-without_honorifics"></a> <a id="without_honorifics-class_method"></a>
The words of a person's name after its leading titles
- **`@return`** [Array<String>]

### `words(name)` <a id="method-c-words"></a> <a id="words-class_method"></a>
- **`@return`** [Array<String>] the words of the folded name
