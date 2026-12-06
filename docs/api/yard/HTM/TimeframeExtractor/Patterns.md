# Module HTM::TimeframeExtractor::Patterns <a id="module-HTM-TimeframeExtractor-Patterns"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/timeframe_extractor.rb |

Regular expressions that find temporal expressions in a query

## Constants
### `COUNT` <a id="constant-COUNT"></a> <a id="COUNT-constant"></a>
A count of units: digits, a written number, "a"/"an", "few" or "several"

### `TEMPORAL` <a id="constant-TEMPORAL"></a> <a id="TEMPORAL-constant"></a>
Patterns for temporal expressions (order matters - more specific first) Each
pattern should match ORIGINAL text (including "few", "a few")

### `THROUGH_NOW` <a id="constant-THROUGH_NOW"></a> <a id="THROUGH_NOW-constant"></a>
Expressions whose timeframe extends from the start of the period to now

### `TIME_UNITS` <a id="constant-TIME_UNITS"></a> <a id="TIME_UNITS-constant"></a>
Time unit patterns for matching
