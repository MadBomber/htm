# Class HTM::Models::EntityAlias <a id="class-HTM-Models-EntityAlias"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/models/entity_alias.rb |

EntityAlias: another spelling of an entity ("Dr. Chen" for "Alice Chen"). An
alias belongs to the entity it was learned for and never moves: when that
entity is merged, its aliases resolve to the entity standing for it (see
Entity.lookup).

## Public Class Methods
### `record(entity_id:, text:)` <a id="method-c-record"></a> <a id="record-class_method"></a>
Record `text` as an alias of an entity, or return the alias already there
(aliases are unique per entity, whatever the case)
- **`@param`** `entity_id` [Integer]
- **`@param`** `text` [String] the alias, already normalized (Entity.normalize_name)
- **`@return`** [EntityAlias]

### `spelled(name)` <a id="method-c-spelled"></a> <a id="spelled-class_method"></a>
Aliases spelled `name`, whatever the case. PostgreSQL lower-cases both sides,
as the unique index does (Ruby's downcase differs from it for some letters).
- **`@param`** `name` [String]
- **`@return`** [Sequel::Dataset]

## Public Instance Methods
### `validate()` <a id="method-i-validate"></a> <a id="validate-instance_method"></a>
Not documented.
