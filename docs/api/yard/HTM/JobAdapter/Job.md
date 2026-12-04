# Class HTM::JobAdapter::Job <a id="class-HTM-JobAdapter-Job"></a>

|  |  |
| --- | --- |
| **Inherits** | Data |
| **Defined in** | lib/htm/job_adapter.rb |

One job to run: the job class and the keyword arguments for its perform

## Attributes
### `job_class` [R] <a id="attribute-i-job_class"></a> <a id="job_class-instance_method"></a>
Returns the value of attribute job_class
- **`@return`** [Object] the current value of job_class

### `params` [R] <a id="attribute-i-params"></a> <a id="params-instance_method"></a>
Returns the value of attribute params
- **`@return`** [Object] the current value of params

## Public Instance Methods
### `name()` <a id="method-i-name"></a> <a id="name-instance_method"></a>
- **`@return`** [String] the job class name

### `run(label)` <a id="method-i-run"></a> <a id="run-instance_method"></a>
Run the job now, logging (not raising) any failure
- **`@param`** `label` [String] how the job was run, for the log ("Inline", "Fiber", ...)
- **`@return`** [Object] the job's result
