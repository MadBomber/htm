# Module HTM::RecallLog <a id="module-HTM-RecallLog"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/recall_log.rb |

The recall log: an optional record of which query returned which memories

Off by default. While recall_log.enabled is set, every HTM#recall writes one
row: the query, the options that narrowed it, the robot, and the ids of the
nodes returned with their scores. No memory content is copied.

    HTM.configure { |config| config.recall_log.enabled = true }
    htm.recall("pgvector index limits", strategy: :hybrid)
    HTM::RecallLog.recent(limit: 5)   # the last recalls, newest first
    HTM::RecallLog.for_node(42)       # the recalls that returned node 42

With the setting off, .record returns at once: no write and no query. A write
that fails is logged as a warning and never raised, so a recall cannot fail
because of its log.

The log is kept small by two limits, each turned off with 0:
recall_log.max_rows (newest rows kept) and recall_log.max_age_days. They are
applied once every recall_log.prune_every logged recalls, decided from the id
of the row just written, so no counter is kept and most recalls only insert.

## Constants
### `MAX_ENTRIES` <a id="constant-MAX_ENTRIES"></a> <a id="MAX_ENTRIES-constant"></a>
Most entries .recent and .for_node return

### `SCORE_KEYS` <a id="constant-SCORE_KEYS"></a> <a id="SCORE_KEYS-constant"></a>
Score columns of a recall row, by strategy: hybrid, vector, fulltext

### `SECONDS_PER_DAY` <a id="constant-SECONDS_PER_DAY"></a> <a id="SECONDS_PER_DAY-constant"></a>
Not documented.

## Public Class Methods
### `enabled?()` <a id="method-c-enabled-3F"></a> <a id="enabled?-class_method"></a>
- **`@return`** [Boolean] true while recalls are logged

### `entries(logs, limit)` <a id="method-c-entries"></a> <a id="entries-class_method"></a>
- **`@param`** `logs` [Sequel::Dataset] recall_logs rows
- **`@param`** `limit` [Integer]
- **`@return`** [Array<Hash>] see .entry

### `entry(log)` <a id="method-c-entry"></a> <a id="entry-class_method"></a>
- **`@param`** `log` [HTM::Models::RecallLog]
- **`@return`** [Hash] { id:, query:, strategy:, filters: (Hash, string keys),
robot_id:, robot: (its name, or nil), results: ([{ 'id' =>, 'score' => }]),
node_ids:, result_count:, created_at: (Time) }

### `for_node(node_id, limit: 20)` <a id="method-c-for_node"></a> <a id="for_node-class_method"></a>
The recalls that returned a node, newest first
- **`@param`** `node_id` [Integer]
- **`@param`** `limit` [Integer] entries at most (capped at MAX_ENTRIES)
- **`@return`** [Array<Hash>] see .entry; each also has rank: (the node's
1-based position in that recall's results) and score: (its score there)

### `guarded(action)` <a id="method-c-guarded"></a> <a id="guarded-class_method"></a>
Run the block; an error it raises is logged as a warning, not raised
- **`@param`** `action` [String] what the block does to the log, for the warning ("written", "pruned")
- **`@return`** [Object, nil] the block's value; nil when it raised

### `jsonable(value)` <a id="method-c-jsonable"></a> <a id="jsonable-class_method"></a>
A value as JSON can hold it: Hash keys and Symbols as Strings, times as
ISO8601, a Range as "begin..end", a model as its id
- **`@param`** `value` [Object]
- **`@return`** [Hash, Array, String, Numeric, Boolean, nil]

### `position(entry, node_id)` <a id="method-c-position"></a> <a id="position-class_method"></a>
- **`@param`** `entry` [Hash] see .entry
- **`@param`** `node_id` [Integer] a node the recall returned
- **`@return`** [Hash] rank: and score: of the node in the entry's results

### `prune!(max_rows: settings.max_rows, max_age_days: settings.max_age_days, now: Time.now)` <a id="method-c-prune-21"></a> <a id="prune!-class_method"></a>
Apply both retention limits now
- **`@param`** `max_rows` [Integer] newest rows to keep (0: no limit)
- **`@param`** `max_age_days` [Numeric] days to keep a row (0: no limit)
- **`@param`** `now` [Time] the moment ages are measured from
- **`@return`** [Integer] rows deleted

### `prune_age(max_age_days, now = Time.now)` <a id="method-c-prune_age"></a> <a id="prune_age-class_method"></a>
- **`@param`** `max_age_days` [Numeric] days to keep a row (0 or less: no limit)
- **`@param`** `now` [Time] the moment ages are measured from
- **`@return`** [Integer] rows deleted

### `prune_due?(id, every = settings.prune_every.to_i)` <a id="method-c-prune_due-3F"></a> <a id="prune_due?-class_method"></a>
- **`@param`** `id` [Integer] id of the row just written
- **`@param`** `every` [Integer] prune once per this many rows (0: never)
- **`@return`** [Boolean] true when it is this row's turn to prune

### `prune_rows(max_rows)` <a id="method-c-prune_rows"></a> <a id="prune_rows-class_method"></a>
- **`@param`** `max_rows` [Integer] newest rows to keep (0 or less: no limit)
- **`@return`** [Integer] rows deleted

### `recent(limit: 20, robot_id: nil)` <a id="method-c-recent"></a> <a id="recent-class_method"></a>
The latest recalls, newest first
- **`@param`** `limit` [Integer] entries at most (capped at MAX_ENTRIES)
- **`@param`** `robot_id` [Integer, nil] only this robot's recalls
- **`@return`** [Array<Hash>] see .entry

### `record(query:, strategy:, filters:, robot_id:, rows:)` <a id="method-c-record"></a> <a id="record-class_method"></a>
Log one recall; does nothing unless enabled, and never raises
- **`@param`** `query` [String] the topic given to recall
- **`@param`** `strategy` [Symbol, String] the search strategy
- **`@param`** `filters` [Hash] the recall options to keep (any values: see .jsonable)
- **`@param`** `robot_id` [Integer, nil] the robot that recalled
- **`@param`** `rows` [Array<Hash>] the rows recall returned (string keys, with 'id')
- **`@return`** [HTM::Models::RecallLog, nil] the row written; nil when the log
is off or the write failed

### `results_of(rows)` <a id="method-c-results_of"></a> <a id="results_of-class_method"></a>
- **`@param`** `rows` [Array<Hash>] recall rows
- **`@return`** [Array<Hash>] { 'id' =>, 'score' =>, 'relevance' => } of each
row, without the keys it has no value for; nothing else of a row is kept

### `score_of(row)` <a id="method-c-score_of"></a> <a id="score_of-class_method"></a>
- **`@param`** `row` [Hash] recall row
- **`@return`** [Float, nil] the score of the strategy that found it (see SCORE_KEYS)

### `settings()` <a id="method-c-settings"></a> <a id="settings-class_method"></a>
- **`@return`** [Object] the recall_log section of the configuration

### `write(query:, strategy:, filters:, robot_id:, rows:)` <a id="method-c-write"></a> <a id="write-class_method"></a>
Insert the row, in a savepoint so that a failure leaves a caller's transaction
usable
- **`@return`** [HTM::Models::RecallLog]
