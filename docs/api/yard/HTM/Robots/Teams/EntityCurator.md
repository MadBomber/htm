# Class HTM::Robots::Teams::EntityCurator <a id="class-HTM-Robots-Teams-EntityCurator"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::Robots::Team](../Team.md) |
| **Defined in** | lib/htm/robots/teams/entity_curator.rb |

Keeps one record per real-world entity: merges the records that name the same
person, organization, place, product or event.

Candidates are pairs of entities of one type, each standing for itself, with
two names or aliases that pg_trgm finds similar
(entity_curator.min_similarity) or of which one is contained in the other
(HTM::Robots::EntityNames.contained?: "Acme" in "Acme Inc", "Dr. Chen" and "A.
Chen" in "Alice Chen"). Sharing a word is not enough: "Alice Chen" and "Bob
Chen" are not a candidate pair. A pair whose names are obviously the same
(HTM::Robots::EntityNames.obvious_rule) is merged without an LLM call, the
less mentioned record into the more mentioned one, unless the two already
answer to names that are obviously different (.family_conflict?: "Acme Inc"
and "Acme Ltd" must not meet in "Acme"); every other pair goes to a robot.
Merges only set merged_into_id, so HTM::Models::Entity#unmerge! undoes one.

A reviewed pair is stamped in the metadata of its lower-id entity
(Actions::EntityPair#stamp) and is not examined again, whatever was decided,
so an undone merge stays undone.

## Constants
### `CONTAINED_SQL` <a id="constant-CONTAINED_SQL"></a> <a id="CONTAINED_SQL-constant"></a>
One name contained in the other, as EntityNames.contained? has it: a shared
word, and one name's words all words or initials of the other's

### `PAIRS_SQL` <a id="constant-PAIRS_SQL"></a> <a id="PAIRS_SQL-constant"></a>
Pairs of entities of one type with similar or contained names that the team
has not reviewed: contained names first, then the most similar. Each name and
alias is folded as EntityNames.fold does and loses what EntityNames::IGNORED
lists for its type; key holds its words, reach its words and their initials.
Binds: :team, :ignored (JSON), :min_similarity, :limit.

### `SLUG` <a id="constant-SLUG"></a> <a id="SLUG-constant"></a>
Not documented.

### `SYSTEM_PROMPT` <a id="constant-SYSTEM_PROMPT"></a> <a id="SYSTEM_PROMPT-constant"></a>
Not documented.

## Attributes
### `current_case` [R] <a id="attribute-i-current_case"></a> <a id="current_case-instance_method"></a>
- **`@return`** [Hash, nil] the pair being handled right now (as #pending
returned it); nil between cases

## Public Class Methods
### `family_conflict?(pair)` <a id="method-c-family_conflict-3F"></a> <a id="family_conflict?-class_method"></a>
Whether the two entities already answer to names that are obviously different
entities (EntityNames.families_conflict?): every name and alias of each, and
of what was merged into each, is compared. Two legal forms must not meet in
the bare name: with "Acme Inc" merged into "Acme", "Acme Ltd" is no longer
obviously "Acme".
- **`@param`** `pair` [Hash] :a, :b and :type, as #pending returns
- **`@return`** [Boolean]

### `keep_first(entities)` <a id="method-c-keep_first"></a> <a id="keep_first-class_method"></a>
Which of two entities an obvious merge keeps: the one mentioned more, the
older one when they are mentioned equally
- **`@param`** `entities` [Array<HTM::Models::Entity>]
- **`@return`** [Array<HTM::Models::Entity>] the one to keep first

### `likeness(pair)` <a id="method-c-likeness"></a> <a id="likeness-class_method"></a>
How a pair's names compare, as the robot is told
- **`@param`** `pair` [Hash] :similarity and :contained, as #pending returns
- **`@return`** [String]

### `obvious_rule(pair)` <a id="method-c-obvious_rule"></a> <a id="obvious_rule-class_method"></a>
The rule by which a pair's names are obviously the same entity
- **`@param`** `pair` [Hash] :a_name, :b_name and :type, as #pending returns
- **`@return`** [Symbol, nil] see HTM::Robots::EntityNames.obvious_rule

## Public Instance Methods
### `brief(pair)` <a id="method-i-brief"></a> <a id="brief-instance_method"></a>
Not documented.

### `mergeable!(from_id, into_id)` <a id="method-i-mergeable-21"></a> <a id="mergeable!-instance_method"></a>
Called by the merge tool: refuses a merge that would join names the obvious
rules say are different entities, such as "Acme Inc" (merged into "Acme") and
"Acme Ltd" (see .family_conflict?)
- **`@param`** `from_id` [Integer]
- **`@param`** `into_id` [Integer]
- **`@raise`** [ArgumentError] when the two families' names conflict
- **`@return`** [nil]

### `pending(limit)` <a id="method-i-pending"></a> <a id="pending-instance_method"></a>
- **`@return`** [Array<Hash>] :a and :b (entity ids, a < b), :type, :a_name, :b_name,
:similarity (the best of their names and aliases), :contained (Boolean)

### `tool_classes()` <a id="method-i-tool_classes"></a> <a id="tool_classes-instance_method"></a>
Not documented.

### `within_case!(entity_ids)` <a id="method-i-within_case-21"></a> <a id="within_case!-instance_method"></a>
Refuses entities a robot was not asked about: its tools may act only on the
two entities of the case it was briefed on
- **`@param`** `entity_ids` [Array<Integer>] the ids a tool was called with
- **`@raise`** [ArgumentError] when one is not an entity of the current case
- **`@return`** [nil]
