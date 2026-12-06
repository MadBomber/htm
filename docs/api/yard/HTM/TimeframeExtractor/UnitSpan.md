# Class HTM::TimeframeExtractor::UnitSpan <a id="class-HTM-TimeframeExtractor-UnitSpan"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/timeframe_extractor/unit_span.rb |

Matching and the tables UnitSpan uses

## Constants
### `AGO` <a id="constant-AGO"></a> <a id="AGO-constant"></a>
A whole "N units ago" expression

### `CLOCK_FIELDS` <a id="constant-CLOCK_FIELDS"></a> <a id="CLOCK_FIELDS-constant"></a>
Time fields (year first) that fix the start of a clock unit

### `ROLLING` <a id="constant-ROLLING"></a> <a id="ROLLING-constant"></a>
Whole "(in the) last/past N units" and "(in the) last/past
hour|minute|second|day", "(in the) past week|month|year" expressions: windows
ending now

### `STEPS` <a id="constant-STEPS"></a> <a id="STEPS-constant"></a>
days, months
:   from the start of one calendar unit to the start of the next

### `WEEK_START_WDAY` <a id="constant-WEEK_START_WDAY"></a> <a id="WEEK_START_WDAY-constant"></a>
Day of the week a week starts on, by configured week_start

## Attributes
### `count` [R] <a id="attribute-i-count"></a> <a id="count-instance_method"></a>
Returns the value of attribute count
- **`@return`** [Object] the current value of count

### `unit` [R] <a id="attribute-i-unit"></a> <a id="unit-instance_method"></a>
Returns the value of attribute unit
- **`@return`** [Object] the current value of unit

## Public Class Methods
### `from(match)` <a id="method-c-from"></a> <a id="from-class_method"></a>
Builds a span from a match with a :unit and an optional :count capture
- **`@param`** `match` [MatchData]
- **`@return`** [UnitSpan]

### `parse(text, week_start: :sunday)` <a id="method-c-parse"></a> <a id="parse-class_method"></a>
Parses a whole rolling or "ago" expression with counts written as digits
- **`@param`** `text` [String] e.g. "last 30 days", "past week", "3 days ago"
- **`@param`** `week_start` [Symbol] :sunday or :monday
- **`@return`** [Range<Time>, nil] nil when text is neither kind

## Public Instance Methods
### `ago(week_start: :sunday, now: Time.now)` <a id="method-i-ago"></a> <a id="ago-instance_method"></a>
The whole unit that the moment count units back falls in: "3 days ago" is that
day, "2 weeks ago" that week, "an hour ago" that clock hour
- **`@param`** `week_start` [Symbol] :sunday or :monday
- **`@param`** `now` [Time]
- **`@return`** [Range<Time>] First to last second of that unit

### `initialize(count:, unit:)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
- **`@param`** `count` [Integer, String] Number of units
- **`@param`** `unit` [String] Unit name, singular or plural ("day", "Hours")
- **`@return`** [UnitSpan] a new instance of UnitSpan

### `rolling(now = Time.now)` <a id="method-i-rolling"></a> <a id="rolling-instance_method"></a>
The span ending now: "last 30 days" is the 30 days up to this moment
- **`@param`** `now` [Time]
- **`@return`** [Range<Time>]

### `seconds()` <a id="method-i-seconds"></a> <a id="seconds-instance_method"></a>
- **`@return`** [Integer] Length of the span in seconds
