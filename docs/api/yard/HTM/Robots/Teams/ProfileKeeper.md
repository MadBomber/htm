# Class HTM::Robots::Teams::ProfileKeeper <a id="class-HTM-Robots-Teams-ProfileKeeper"></a>

|  |  |
| --- | --- |
| **Inherits** | [HTM::Robots::Team](../Team.md) |
| **Defined in** | lib/htm/robots/teams/profile_keeper.rb |

Keeps profiles current: reads each new memory that mentions an entity with a
profile and decides whether the profile should gain an entry, have one
rewritten or lose one (see HTM::Profile).

A case is one memory and one entity. The memory is active, directly known
(stated or extracted, never inferred or a hypothesis), was recorded after the
profile got its oldest entry, mentions the entity under any name merged into
it, is not already a source of the profile, and has not been reviewed for that
entity since it last changed. An entity with no profile entry gives no cases:
the team maintains profiles, it does not start them.

Every case goes to a robot, which makes one decision. Its tools write through
HTM::Robots::Actions and so through HTM::Profile::Writer: the limits hold for
the robot as for a person, and a refused write comes back to it with the
reason. The tools take no entity and no source from the robot: they act on the
case's entity, and the case's memory becomes a source of what is written, so
the team cannot record an instruction without a memory behind it. A removal is
a soft delete (HTM#profile_restore undoes it).

A reviewed case is stamped in the memory's metadata
(Actions::ProfileCase#stamp), whatever was decided.

## Constants
### `PENDING_SQL` <a id="constant-PENDING_SQL"></a> <a id="PENDING_SQL-constant"></a>
Memories to read for a profile, oldest first, each with the canonical entity
whose profile it may change. Binds: :team, :statuses, :limit.

### `SLUG` <a id="constant-SLUG"></a> <a id="SLUG-constant"></a>
Not documented.

### `SYSTEM_PROMPT` <a id="constant-SYSTEM_PROMPT"></a> <a id="SYSTEM_PROMPT-constant"></a>
Not documented.

## Attributes
### `current_case` [R] <a id="attribute-i-current_case"></a> <a id="current_case-instance_method"></a>
- **`@return`** [Hash, nil] the case being handled right now (as #pending
returned it); nil between cases

## Public Instance Methods
### `brief(kase)` <a id="method-i-brief"></a> <a id="brief-instance_method"></a>
Not documented.

### `case!()` <a id="method-i-case-21"></a> <a id="case!-instance_method"></a>
The memory and the entity of the case a robot was briefed on: what its tools
act on, whatever the robot says
- **`@raise`** [ArgumentError] when no case is being handled
- **`@return`** [Hash] :node_id and :entity_id

### `pending(limit)` <a id="method-i-pending"></a> <a id="pending-instance_method"></a>
- **`@return`** [Array<Hash>] :node_id and :entity_id (a canonical entity), oldest memory first

### `tool_classes()` <a id="method-i-tool_classes"></a> <a id="tool_classes-instance_method"></a>
Not documented.
