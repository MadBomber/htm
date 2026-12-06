# Module HTM::TimeframeExtractor::Weekend <a id="module-HTM-TimeframeExtractor-Weekend"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/timeframe_extractor/weekend.rb |

Weekend phrases, resolved looking back from `now` (recall asks about the
past). Every span runs Saturday 00:00 through Sunday 23:59:59.

*   "this weekend": the weekend in progress; Monday to Friday, the one that
    just ended
*   "last weekend" (1 weekend ago) and "N weekends ago": counted back from the
    latest weekend that has ended, so on a Saturday or Sunday "last weekend"
    is the one before the weekend in progress

## Public Class Methods
### `ago(count, now = Time.now)` <a id="method-c-ago"></a> <a id="ago-class_method"></a>
- **`@param`** `count` [Integer] weekends back; 1 is "last weekend"
- **`@param`** `now` [Time]
- **`@return`** [Range<Time>]

### `latest_saturday(date)` <a id="method-c-latest_saturday"></a> <a id="latest_saturday-class_method"></a>
- **`@param`** `date` [Date]
- **`@return`** [Date] the Saturday of the latest weekend that has begun by +date+

### `span(saturday)` <a id="method-c-span"></a> <a id="span-class_method"></a>
- **`@param`** `saturday` [Date]
- **`@return`** [Range<Time>] Saturday 00:00 .. Sunday 23:59:59 (local time)

### `this(now = Time.now)` <a id="method-c-this"></a> <a id="this-class_method"></a>
- **`@param`** `now` [Time]
- **`@return`** [Range<Time>] the "this weekend" span

### `weekend?(date)` <a id="method-c-weekend-3F"></a> <a id="weekend?-class_method"></a>
- **`@param`** `date` [Date]
- **`@return`** [Boolean]
