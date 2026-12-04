# Class HTM::Jobs::LlmCallTimer <a id="class-HTM-Jobs-LlmCallTimer"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/jobs/llm_call_timer.rb |

Times one LLM call made by a background job and records the outcome through
HTM::Telemetry: a latency sample plus a job counter increment.

**`@example`**
```ruby
timer = HTM::Jobs::LlmCallTimer.start(job: 'tags', latency: :tag_latency, provider: :lms)
tags = HTM::TagService.extract(text)
timer.success
```

## Attributes
### `job` [R] <a id="attribute-i-job"></a> <a id="job-instance_method"></a>
Returns the value of attribute job
- **`@return`** [Object] the current value of job

### `latency` [R] <a id="attribute-i-latency"></a> <a id="latency-instance_method"></a>
Returns the value of attribute latency
- **`@return`** [Object] the current value of latency

### `provider` [R] <a id="attribute-i-provider"></a> <a id="provider-instance_method"></a>
Returns the value of attribute provider
- **`@return`** [Object] the current value of provider

### `started_at` [R] <a id="attribute-i-started_at"></a> <a id="started_at-instance_method"></a>
Returns the value of attribute started_at
- **`@return`** [Object] the current value of started_at

## Public Class Methods
### `now()` <a id="method-c-now"></a> <a id="now-class_method"></a>
- **`@return`** [Float] the monotonic clock, in seconds

### `start(job:, latency:, provider:)` <a id="method-c-start"></a> <a id="start-class_method"></a>
Start timing a call
- **`@param`** `job` [String] job name used in the job counter ('embedding', 'tags')
- **`@param`** `latency` [Symbol] HTM::Telemetry histogram to record into
- **`@param`** `provider` [Symbol, String] LLM provider making the call
- **`@return`** [LlmCallTimer]

## Public Instance Methods
### `circuit_open()` <a id="method-i-circuit_open"></a> <a id="circuit_open-instance_method"></a>
Record a call refused by an open circuit breaker (no latency sample)

### `elapsed_ms(at = self.class.now)` <a id="method-i-elapsed_ms"></a> <a id="elapsed_ms-instance_method"></a>
- **`@param`** `at` [Float] monotonic clock reading to measure up to
- **`@return`** [Integer] milliseconds since the timer started

### `error()` <a id="method-i-error"></a> <a id="error-instance_method"></a>
Record a failed call

### `success()` <a id="method-i-success"></a> <a id="success-instance_method"></a>
Record a successful call
