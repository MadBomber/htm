# Class HTM::Robots::Supervisor::Roster <a id="class-HTM-Robots-Supervisor-Roster"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/robots/supervisor.rb |

The teams, and which of them sit out after raising

## Attributes
### `teams` [R] <a id="attribute-i-teams"></a> <a id="teams-instance_method"></a>
Returns the value of attribute teams.

## Public Instance Methods
### `benched?(slug)` <a id="method-i-benched-3F"></a> <a id="benched?-instance_method"></a>
Whether the team with this slug is still sitting out
- **`@return`** [Boolean]

### `initialize(teams, bench_seconds)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `teams` [Array<Team>]
- **`@param`** `bench_seconds` [Numeric] how long a team that raised sits out
- **`@return`** [Roster] a new instance of Roster

### `work()` <a id="method-i-work"></a> <a id="work-instance_method"></a>
One batch from every team not on the bench
- **`@return`** [Integer] cases handled across the teams
