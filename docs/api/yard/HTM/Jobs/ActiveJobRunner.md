# Class HTM::Jobs::ActiveJobRunner <a id="class-HTM-Jobs-ActiveJobRunner"></a>

|  |  |
| --- | --- |
| **Inherits** | ActiveJob::Base |
| **Defined in** | lib/htm/jobs/active_job_runner.rb |

The ActiveJob class every HTM job is enqueued through (job backend
:active_job); see Runner

**`@example`**
```ruby
HTM::Jobs::ActiveJobRunner.perform_later("HTM::Jobs::GenerateEmbeddingJob", { "node_id" => 42 })
```

## Public Instance Methods
### `perform(job_name, params)` <a id="method-i-perform"></a> <a id="perform-instance_method"></a>
- **`@param`** `job_name` [String] the HTM job's class name
- **`@param`** `params` [Hash] its arguments
