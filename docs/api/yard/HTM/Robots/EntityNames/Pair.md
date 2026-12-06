# Class HTM::Robots::EntityNames::Pair <a id="class-HTM-Robots-EntityNames-Pair"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/robots/entity_names.rb |

Two names of entities of one type, and the ways they can be the same

## Attributes
### `first` [R] <a id="attribute-i-first"></a> <a id="first-instance_method"></a>
Returns the value of attribute first
- **`@return`** [Object] the current value of first

### `second` [R] <a id="attribute-i-second"></a> <a id="second-instance_method"></a>
Returns the value of attribute second
- **`@return`** [Object] the current value of second

## Public Instance Methods
### `conflict?(type)` <a id="method-i-conflict-3F"></a> <a id="conflict?-instance_method"></a>
Whether the names are obviously two different entities of `type`: one surname
under two titles, one organization name under two legal forms
- **`@param`** `type` [String] the entity type both have
- **`@return`** [Boolean]

### `different_forms?()` <a id="method-i-different_forms-3F"></a> <a id="different_forms?-instance_method"></a>
Whether the names are two organizations': one name under two different legal
forms ("Acme Inc" and "Acme Ltd")
- **`@return`** [Boolean]

### `different_titles?()` <a id="method-i-different_titles-3F"></a> <a id="different_titles?-instance_method"></a>
Whether the names are two people's: one surname under two different titles
("Mr. Chen" and "Mrs. Chen")
- **`@return`** [Boolean]

### `rule(type)` <a id="method-i-rule"></a> <a id="rule-instance_method"></a>
The first rule that says the names are the same entity
- **`@param`** `type` [String] the entity type both have
- **`@return`** [Symbol, nil] a RULES key; nil too when the names differ in a symbol

### `same_organization?()` <a id="method-i-same_organization-3F"></a> <a id="same_organization?-instance_method"></a>
Whether the names are one organization's: the same name, where one leaves out
the legal form or both give the same one ("Acme Corp" is "Acme" and "Acme
Corporation", but "Acme Inc" is not "Acme Ltd")
- **`@return`** [Boolean]

### `same_person?()` <a id="method-i-same_person-3F"></a> <a id="same_person?-instance_method"></a>
Whether the names are one person's, with and without a title, or with two
titles ("Dr. Alice Chen" is "Alice Chen" and "Mr Alice Chen"). A title and one
word do not identify a person: "Mr. Chen" is not obviously "Mrs. Chen", "Dr.
Chen" or "Chen".
- **`@return`** [Boolean]

### `same_spelling?()` <a id="method-i-same_spelling-3F"></a> <a id="same_spelling?-instance_method"></a>
Whether the names differ only in case, spacing, periods, commas, apostrophes,
or a hyphen where the other has a space. Any other symbol is part of the name:
"C" is not "C++" or "C#".
- **`@return`** [Boolean]

### `same_symbols?()` <a id="method-i-same_symbols-3F"></a> <a id="same_symbols?-instance_method"></a>
Whether both names carry the same symbols (see EntityNames.symbols). Folding
drops every symbol, so no rule may call two names the same unless this holds.
- **`@return`** [Boolean]
