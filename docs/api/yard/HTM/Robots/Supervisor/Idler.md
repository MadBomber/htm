# Class HTM::Robots::Supervisor::Idler <a id="class-HTM-Robots-Supervisor-Idler"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/robots/supervisor.rb |

Waits out idle periods; #stop! ends the run and cuts a wait short

## Public Instance Methods
### `idle()` <a id="method-i-idle"></a> <a id="idle-instance_method"></a>
Waits one idle period, unless stopped

### `initialize(seconds, sleeper: method(:wait))` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `seconds` [Numeric] length of an idle period
- **`@param`** `sleeper` [#call] waits n seconds; a test seam
- **`@return`** [Idler] a new instance of Idler

### `resume()` <a id="method-i-resume"></a> <a id="resume-instance_method"></a>
Clears a previous stop so a new run can start

### `stop!()` <a id="method-i-stop-21"></a> <a id="stop!-instance_method"></a>
Not documented.

### `stopped?()` <a id="method-i-stopped-3F"></a> <a id="stopped?-instance_method"></a>
- **`@return`** [Boolean]
