# Class HTM::Jobs::SidekiqRunner <a id="class-HTM-Jobs-SidekiqRunner"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Includes** | Sidekiq::Worker |
| **Defined in** | lib/htm/jobs/sidekiq_runner.rb |

The Sidekiq job every HTM job is enqueued through (job backend :sidekiq); see
Runner. Sidekiq arguments must be JSON, so params travel with String keys.

**`@example`**
```ruby
HTM::Jobs::SidekiqRunner.perform_async("HTM::Jobs::GenerateEmbeddingJob", { "node_id" => 42 })
```

## Public Instance Methods
### `perform(job_name, params)` <a id="method-i-perform"></a> <a id="perform-instance_method"></a>
- **`@param`** `job_name` [String] the HTM job's class name
- **`@param`** `params` [Hash] its arguments
