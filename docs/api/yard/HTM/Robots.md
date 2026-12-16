# Module HTM::Robots <a id="module-HTM-Robots"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/robots.rb, lib/htm/robots/team.rb, lib/htm/robots/tools.rb, lib/htm/robots/actions.rb, lib/htm/robots/neighbors.rb, lib/htm/robots/node_brief.rb, lib/htm/robots/supervisor.rb, lib/htm/robots/entity_brief.rb, lib/htm/robots/entity_names.rb, lib/htm/robots/node_reviews.rb, lib/htm/robots/profile_brief.rb, lib/htm/robots/entity_actions.rb, lib/htm/robots/profile_actions.rb, lib/htm/robots/teams/archivist.rb, lib/htm/robots/teams/tag_curator.rb, lib/htm/robots/teams/consolidator.rb, lib/htm/robots/teams/entity_curator.rb, lib/htm/robots/teams/profile_keeper.rb, lib/htm/robots/teams/contradiction_detector.rb |

Background robot teams (built on robot_lab) that keep long-term memory in
shape. They act directly; removals are soft deletes.

*   tag_curator:            merges duplicate tags in the hierarchy
*   consolidator:           merges near-duplicate memories
*   contradiction_detector: retires memories newer ones contradict
*   archivist:              replaces cold memories with digests
*   entity_curator:         merges duplicate entities (reversibly)
*   profile_keeper:         keeps entity profiles current from new memories

**@example Constant attention in a long-running process**
```ruby
supervisor = HTM::Robots.start   # background thread
...
HTM::Robots.stop
```

**@example One pass, in the foreground**
```ruby
HTM::Robots.supervisor.cycle
```

## Public Class Methods
### `deep_symbolize(value)` <a id="method-c-deep_symbolize"></a> <a id="deep_symbolize-class_method"></a>
Not documented.

### `run_until(stop, names: nil, poll: 0.5)` <a id="method-c-run_until"></a> <a id="run_until-class_method"></a>
Runs the teams in the foreground until `stop` returns true; the supervisor
works in its own thread so a signal handler only has to flip a flag (Queue and
Thread#join are not allowed in trap context)
- **`@param`** `names` [Array<String>, nil] teams to run (default: configured)
- **`@param`** `stop` [#call] polled every +poll+ seconds
- **`@return`** [Supervisor]

### `running()` <a id="method-c-running"></a> <a id="running-class_method"></a>
Not documented.

### `settings(config = HTM.config)` <a id="method-c-settings"></a> <a id="settings-class_method"></a>
Robot settings from HTM.config.robots, as a symbol-keyed Hash with the team
sections nested; the robot model falls back to the tag model
- **`@param`** `config` [HTM::Config]
- **`@return`** [Hash]

### `start(names = nil)` <a id="method-c-start"></a> <a id="start-class_method"></a>
Starts the process-wide supervisor in a background thread
- **`@return`** [Supervisor]

### `status(names = nil, limit: 1000)` <a id="method-c-status"></a> <a id="status-class_method"></a>
Cases waiting per team, found by SQL only (no LLM calls)
- **`@return`** [Hash{String => Integer}]

### `stop()` <a id="method-c-stop"></a> <a id="stop-class_method"></a>
Not documented.

### `supervisor(names = nil, settings: self.settings)` <a id="method-c-supervisor"></a> <a id="supervisor-class_method"></a>
Not documented.

### `team_class(name)` <a id="method-c-team_class"></a> <a id="team_class-class_method"></a>
The Team class for a slug
- **`@raise`** [ArgumentError] for an unknown team

### `team_classes()` <a id="method-c-team_classes"></a> <a id="team_classes-class_method"></a>
Every team class by its slug
- **`@return`** [Hash{String => Class}]

### `teams(names = nil, settings: self.settings)` <a id="method-c-teams"></a> <a id="teams-class_method"></a>
Builds the named teams, or the configured ones when no names are given
- **`@param`** `names` [Array<String,Symbol>, nil]
- **`@return`** [Array<Team>]
