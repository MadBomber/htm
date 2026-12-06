# Module HTM::Jobs::Runner <a id="module-HTM-Jobs-Runner"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/jobs/runner.rb |

Runs an HTM job named in a queue payload. ActiveJob and Sidekiq store a job as
its class name plus JSON arguments; ActiveJobRunner and SidekiqRunner (named
constants a worker process can load) hand both to Runner, which turns them
back into a call to the job's perform.

## Constants
### `JOB_NAME` <a id="constant-JOB_NAME"></a> <a id="JOB_NAME-constant"></a>
A job class name under HTM::Jobs

### `QUEUE` <a id="constant-QUEUE"></a> <a id="QUEUE-constant"></a>
Queue for HTM's jobs in ActiveJob and Sidekiq

## Public Class Methods
### `job_class(job_name)` <a id="method-c-job_class"></a> <a id="job_class-class_method"></a>
The HTM::Jobs class `job_name` names; nothing outside HTM::Jobs, so a queue
payload cannot name an arbitrary class
- **`@param`** `job_name` [String]
- **`@raise`** [HTM::Error] when +job_name+ is not an HTM job
- **`@return`** [Class]

### `payload(job_class, params)` <a id="method-c-payload"></a> <a id="payload-class_method"></a>
The queue payload for `job_class` and `params`
- **`@param`** `job_class` [Class] an HTM::Jobs class
- **`@param`** `params` [Hash] keyword arguments for its perform
- **`@return`** [Array(String, Hash)] the class name and String-keyed params

### `run(job_name, params)` <a id="method-c-run"></a> <a id="run-class_method"></a>
Run the job a payload names
- **`@param`** `job_name` [String] e.g. "HTM::Jobs::GenerateEmbeddingJob"
- **`@param`** `params` [Hash] its arguments, String or Symbol keys
- **`@raise`** [HTM::Error] when +job_name+ is not an HTM job
- **`@return`** [Object] the job's result
