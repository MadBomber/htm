# Module HTM::EventTime <a id="module-HTM-EventTime"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/event_time.rb |

Event time: when a memory happened, as opposed to when HTM stored it.

Turns caller input (Time, Date, ISO8601 or natural language) into a Time,
checks time axes, and infers the event time a piece of text states relative to
when it was written ("yesterday", "3 days ago", "last Tuesday", "March 3,
2025", "in 1969").

Inference is deterministic (Chronic), never calls an LLM, and only accepts
times at or before the moment the text was written.

## Constants
### `AXES` <a id="constant-AXES"></a> <a id="AXES-constant"></a>
Time axes a timeframe can read: when it happened, or when it was stored

### `COUNT` <a id="constant-COUNT"></a> <a id="COUNT-constant"></a>
Not documented.

### `PATTERNS` <a id="constant-PATTERNS"></a> <a id="PATTERNS-constant"></a>
Time expressions a statement can carry, most specific first

### `SOURCES` <a id="constant-SOURCES"></a> <a id="SOURCES-constant"></a>
Where a node's occurred_at came from

### `WORD_COUNTS` <a id="constant-WORD_COUNTS"></a> <a id="WORD_COUNTS-constant"></a>
Written counts as numbers, for "two weeks ago"

## Public Class Methods
### `axis!(axis)` <a id="method-c-axis-21"></a> <a id="axis!-class_method"></a>
- **`@param`** `axis` [Symbol, String, nil] :event (default when nil) or :recorded
- **`@raise`** [ArgumentError] for any other axis
- **`@return`** [Symbol]

### `chronic(text, now:)` <a id="method-c-chronic"></a> <a id="chronic-class_method"></a>
- **`@return`** [Range<Time>, nil] Chronic's span for +text+, read as the past

### `coerce(value, name = 'time', now: Time.now)` <a id="method-c-coerce"></a> <a id="coerce-class_method"></a>
A caller's time argument as a Time
- **`@param`** `value` [nil, Time, Date, DateTime, String] ISO8601 or natural
language ("yesterday", "last Tuesday", "March 3, 2025")
- **`@param`** `name` [String] argument name for the error message
- **`@param`** `now` [Time] what relative expressions are relative to
- **`@raise`** [ArgumentError] for an unparseable value
- **`@return`** [Time, nil]

### `derived_from(*sources)` <a id="method-c-derived_from"></a> <a id="derived_from-class_method"></a>
The event-time columns a derived node (proposition, digest, merge) takes from
the node(s) it comes from
- **`@param`** `sources` [Array<#occurred_at>] nodes or rows with occurred_at,
occurred_until, valid_from, valid_until
- **`@return`** [Hash] occurred_at: (earliest), occurred_until: (latest end,
when the span is longer than an instant), valid_from:, valid_until:
(from a single source only), time_source: 'derived'

### `expression_time(expression, reference)` <a id="method-c-expression_time"></a> <a id="expression_time-class_method"></a>
- **`@return`** [Time, nil] start of the period +expression+ names

### `for_content(content, now: Time.now, **times)` <a id="method-c-for_content"></a> <a id="for_content-class_method"></a>
The event-time columns for a new node

A stated occurred_at wins ('stated'); otherwise, with event_time.infer on, a
time the content states ('inferred'); otherwise none, and the database sets
occurred_at to created_at ('recorded').
- **`@param`** `content` [String] the memory text
- **`@param`** `occurred_at` [Time, nil] when it happened, as the caller stated
- **`@param`** `occurred_until` [Time, nil] end of the event span
- **`@param`** `valid_from` [Time, nil] when the stated state became true
- **`@param`** `valid_until` [Time, nil] when it stopped being true
- **`@param`** `now` [Time] when the content is being recorded
- **`@return`** [Hash] node columns: time_source:, plus the given times and
any inferred occurred_at

### `for_derived_text(text, source)` <a id="method-c-for_derived_text"></a> <a id="for_derived_text-class_method"></a>
Event-time columns for text derived from `source` (a proposition): a time the
text states, read relative to when the source was recorded, else the source's
own event time
- **`@param`** `text` [String] the derived text
- **`@param`** `source` [HTM::Models::Node] the node it was derived from
- **`@return`** [Hash] node columns

### `infer(content, reference: Time.now)` <a id="method-c-infer"></a> <a id="infer-class_method"></a>
The event time `content` states, read relative to `reference` (when the text
was written). The first expression found wins.
- **`@param`** `content` [String]
- **`@param`** `reference` [Time] when the text was written
- **`@return`** [Time, nil] nil when the text states no past time

### `normalize_count(expression)` <a id="method-c-normalize_count"></a> <a id="normalize_count-class_method"></a>
"a few days ago" => "3 days ago" (Chronic reads digits only)

### `parse(text, name, now:)` <a id="method-c-parse"></a> <a id="parse-class_method"></a>
- **`@raise`** [ArgumentError] when the text is not a time
- **`@return`** [Time, nil] nil for blank text

### `span_of(source)` <a id="method-c-span_of"></a> <a id="span_of-class_method"></a>
- **`@return`** [Array(Time, Time)] when +source+ started and ended (its start when it has no end)

### `validity_of(source)` <a id="method-c-validity_of"></a> <a id="validity_of-class_method"></a>
- **`@return`** [Hash] +source+'s valid_from: and valid_until:

### `value(source, field)` <a id="method-c-value"></a> <a id="value-class_method"></a>
- **`@return`** [Object, nil] the field of a model or a row Hash
