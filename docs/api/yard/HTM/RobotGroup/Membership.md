# Class HTM::RobotGroup::Membership <a id="class-HTM-RobotGroup-Membership"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Extended by** | Forwardable |
| **Defined in** | lib/htm/robot_group/membership.rb |

The robots in a RobotGroup, by name, in two rosters: active robots answer and
remember; passive robots stand by for failover. Creates the HTM instance for
each robot it enrolls.

## Attributes
### `max_tokens` [R] <a id="attribute-i-max_tokens"></a> <a id="max_tokens-instance_method"></a>
Maximum token budget for each member's working memory
- **`@return`** [Integer]

## Public Instance Methods
### `active?(robot_name)` <a id="method-i-active-3F"></a> <a id="active?-instance_method"></a>
- **`@return`** [Boolean] true if robot_name is an active member

### `active_robot_names()` <a id="method-i-active_robot_names"></a> <a id="active_robot_names-instance_method"></a>
- **`@return`** [Array<String>] Names of the active members

### `add_active(robot_name)` <a id="method-i-add_active"></a> <a id="add_active-instance_method"></a>
Enrolls a new active member
- **`@param`** `robot_name` [String]
- **`@raise`** [ArgumentError] if robot_name is already a member
- **`@return`** [HTM] The member's HTM instance

### `add_passive(robot_name)` <a id="method-i-add_passive"></a> <a id="add_passive-instance_method"></a>
Enrolls a new passive member
- **`@param`** `robot_name` [String]
- **`@raise`** [ArgumentError] if robot_name is already a member
- **`@return`** [HTM] The member's HTM instance

### `all()` <a id="method-i-all"></a> <a id="all-instance_method"></a>
- **`@return`** [Hash{String => HTM}] All members by name, active first

### `demote(robot_name)` <a id="method-i-demote"></a> <a id="demote-instance_method"></a>
Moves an active member to the passive roster
- **`@param`** `robot_name` [String]
- **`@raise`** [ArgumentError] if robot_name is not active or is the last active member
- **`@return`** [HTM] The member's HTM instance

### `failover!()` <a id="method-i-failover-21"></a> <a id="failover!-instance_method"></a>
Promotes the first passive member to active
- **`@raise`** [RuntimeError] if there are no passive members
- **`@return`** [String] Name of the promoted robot

### `fetch!(robot_name)` <a id="method-i-fetch-21"></a> <a id="fetch!-instance_method"></a>
- **`@param`** `robot_name` [String]
- **`@raise`** [ArgumentError] if robot_name is not a member
- **`@return`** [HTM] The member's HTM instance

### `first_member()` <a id="method-i-first_member"></a> <a id="first_member-instance_method"></a>
- **`@return`** [HTM, nil] The first active member, else the first passive one

### `initialize(max_tokens:)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `max_tokens` [Integer] Working memory size for each new member
- **`@return`** [Membership] a new instance of Membership

### `member?(robot_name)` <a id="method-i-member-3F"></a> <a id="member?-instance_method"></a>
- **`@param`** `robot_name` [String]
- **`@return`** [Boolean] true if robot_name is an active or passive member

### `member_ids()` <a id="method-i-member_ids"></a> <a id="member_ids-instance_method"></a>
- **`@return`** [Array<Integer>] Database IDs of all members, active first

### `others(robot_id)` <a id="method-i-others"></a> <a id="others-instance_method"></a>
- **`@param`** `robot_id` [Integer] Robot to leave out
- **`@return`** [Array<HTM>] Every member except the one with robot_id

### `passive?(robot_name)` <a id="method-i-passive-3F"></a> <a id="passive?-instance_method"></a>
- **`@return`** [Boolean] true if robot_name is a passive member

### `passive_robot_names()` <a id="method-i-passive_robot_names"></a> <a id="passive_robot_names-instance_method"></a>
- **`@return`** [Array<String>] Names of the passive members

### `primary(originator = nil)` <a id="method-i-primary"></a> <a id="primary-instance_method"></a>
The member that acts for the group: the originator when it is a member,
otherwise the first active member
- **`@param`** `originator` [String, nil] Preferred member name
- **`@raise`** [RuntimeError] if there are no active members
- **`@return`** [HTM]

### `promote(robot_name)` <a id="method-i-promote"></a> <a id="promote-instance_method"></a>
Moves a passive member to the active roster
- **`@param`** `robot_name` [String]
- **`@raise`** [ArgumentError] if robot_name is not a passive member
- **`@return`** [HTM] The member's HTM instance

### `remove(robot_name)` <a id="method-i-remove"></a> <a id="remove-instance_method"></a>
Removes a member and clears its working memory flags in the database
- **`@param`** `robot_name` [String]
- **`@return`** [Integer, nil] Number of working memory flags cleared, or nil if not a member
