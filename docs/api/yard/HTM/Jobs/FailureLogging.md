# Module HTM::Jobs::FailureLogging <a id="module-HTM-Jobs-FailureLogging"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/jobs/failure_logging.rb |

Failure logging shared by the background jobs

**`@example`**
```ruby
class GenerateTagsJob
  extend HTM::Jobs::FailureLogging
end
```
