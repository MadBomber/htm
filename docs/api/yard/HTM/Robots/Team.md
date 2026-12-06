# Class HTM::Robots::Team <a id="class-HTM-Robots-Team"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Includes** | [HTM::Robots::NodeReviews](NodeReviews.md) |
| **Defined in** | lib/htm/robots/team.rb |

A team watches one kind of problem in memory.

The cheap part is SQL: #pending finds cases that may need attention. Cases
that clearly need nothing are cleared without an LLM call (#needs_robot?); the
rest go to a fresh robot with the team's tools, which decides and acts. Each
case is marked reviewed afterwards (#mark_reviewed) so the team moves on, and
it comes back only when the memory involved changes.

Subclasses define SLUG, SYSTEM_PROMPT, #tool_classes, #pending, #brief and
#mark_reviewed, and may override the private #robot_case? that #needs_robot?
asks and the private #settle that handles a case no robot is needed for.

## Constants
### `DECIDE` <a id="constant-DECIDE"></a> <a id="DECIDE-constant"></a>
Not documented.

## Attributes
### `decisions` [R] <a id="attribute-i-decisions"></a> <a id="decisions-instance_method"></a>
Returns the value of attribute decisions.

## Public Instance Methods
### `htm()` <a id="method-i-htm"></a> <a id="htm-instance_method"></a>
The HTM instance this team acts as, named after the team

### `initialize(htm: nil, settings: Robots.settings, robot_factory: method(:build_robot))` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `htm` [HTM, nil] Instance the team writes through (digest nodes); built on first use
- **`@param`** `settings` [Hash] Team settings (see Robots.settings)
- **`@param`** `robot_factory` [#call, nil] Builds the robot for one case; a test seam
- **`@return`** [Team] a new instance of Team

### `needs_robot?(candidate)` <a id="method-i-needs_robot-3F"></a> <a id="needs_robot?-instance_method"></a>
Whether a case goes to a robot; cases that clearly need nothing are marked
reviewed without an LLM call
- **`@return`** [Boolean]

### `pending_count(limit: 1000)` <a id="method-i-pending_count"></a> <a id="pending_count-instance_method"></a>
Cases waiting for this team, without handling them

### `record(decision, result)` <a id="method-i-record"></a> <a id="record-instance_method"></a>
Called by the tools: what the robot decided for the current case

### `setting(key, team: slug.to_sym)` <a id="method-i-setting"></a> <a id="setting-instance_method"></a>
A setting from this team's section, or from another team's

### `slug()` <a id="method-i-slug"></a> <a id="slug-instance_method"></a>
Not documented.

### `system_prompt()` <a id="method-i-system_prompt"></a> <a id="system_prompt-instance_method"></a>
The instructions every robot of this team starts from

### `work_once(limit:)` <a id="method-i-work_once"></a> <a id="work_once-instance_method"></a>
Handles up to `limit` pending cases
- **`@return`** [Integer] cases handled (with or without a robot)
