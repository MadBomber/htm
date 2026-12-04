# Class HTM::Robots::Supervisor <a id="class-HTM-Robots-Supervisor"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/robots/supervisor.rb |

Keeps the teams working: each cycle gives every team one batch, and when a
whole cycle finds nothing to do the supervisor idles for robots.idle_seconds
before looking again. A team that raises is logged and benched for one idle
period; the others keep going.

## Attributes
### `cycles` [R] <a id="attribute-i-cycles"></a> <a id="cycles-instance_method"></a>
Returns the value of attribute cycles.

## Public Instance Methods
### `cycle()` <a id="method-i-cycle"></a> <a id="cycle-instance_method"></a>
One pass over the teams
- **`@return`** [Integer] cases handled across all teams

### `initialize(teams:, idle_seconds: Robots.settings[:idle_seconds], **idler_options)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `teams` [Array<Team>]
- **`@param`** `idle_seconds` [Numeric] pause after a cycle with no work
- **`@param`** `idler_options` [Hash] sleeper: (#call) waits n seconds; a test seam
- **`@return`** [Supervisor] a new instance of Supervisor

### `run(max_cycles: nil)` <a id="method-i-run"></a> <a id="run-instance_method"></a>
Works until #stop (or until `max_cycles`, for tests and one-shot runs)

### `running?()` <a id="method-i-running-3F"></a> <a id="running?-instance_method"></a>
- **`@return`** [Boolean]

### `start()` <a id="method-i-start"></a> <a id="start-instance_method"></a>
Runs in a background thread
- **`@return`** [Thread]

### `stop()` <a id="method-i-stop"></a> <a id="stop-instance_method"></a>
Not documented.

### `teams()` <a id="method-i-teams"></a> <a id="teams-instance_method"></a>
Not documented.
