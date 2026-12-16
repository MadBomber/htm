# Class HTM::Workflows::RememberWorkflow <a id="class-HTM-Workflows-RememberWorkflow"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Defined in** | lib/htm/workflows/remember_workflow.rb |

RememberWorkflow orchestrates the parallel processing of node enrichment

Uses simple_flow to manage the dependency graph and parallel execution of
embedding generation, tag extraction, and proposition extraction.

The workflow structure:
    save_node (no deps) -> embedding, tags, propositions (parallel)

**@example Basic usage with fiber concurrency**
```ruby
workflow = HTM::Workflows::RememberWorkflow.new(htm_instance)
node_id = workflow.call(content: "PostgreSQL is great", tags: ["database"])
```

**@example With inline execution (for testing)**
```ruby
workflow = HTM::Workflows::RememberWorkflow.new(htm_instance, concurrency: :threads)
node_id = workflow.call(content: "Test content")
```

## Attributes
### `htm` [R] <a id="attribute-i-htm"></a> <a id="htm-instance_method"></a>
Returns the value of attribute htm.

### `pipeline` [R] <a id="attribute-i-pipeline"></a> <a id="pipeline-instance_method"></a>
Returns the value of attribute pipeline.

## Public Class Methods
### `passthrough(&action)` <a id="method-c-passthrough"></a> <a id="passthrough-class_method"></a>
A step that runs `action` on the node's state and passes the value on
unchanged
- **`@return`** [Proc]
- **`@yieldparam`** `state` [NodeState]

### `pipeline_steps(store)` <a id="method-c-pipeline_steps"></a> <a id="pipeline_steps-class_method"></a>
The workflow's steps
- **`@param`** `store` [#call] saves the node (see saving_step)
- **`@return`** [Hash{Symbol => Array}] step name => [callable, dependencies]

### `saving_step(store)` <a id="method-c-saving_step"></a> <a id="saving_step-class_method"></a>
A step that saves the node, recording what `store` returns in the context
- **`@param`** `store` [#call] takes the workflow input as keywords and returns
a Hash of context key => value
- **`@return`** [Proc]

### `with_context(result, values)` <a id="method-c-with_context"></a> <a id="with_context-class_method"></a>
- **`@param`** `result` [SimpleFlow::Result]
- **`@param`** `values` [Hash] context key => value
- **`@return`** [SimpleFlow::Result] result with every value added to its context

## Public Instance Methods
### `call(content:, tags: [], metadata: {}, status: 'asserted')` <a id="method-i-call"></a> <a id="call-instance_method"></a>
Execute the remember workflow
- **`@param`** `content` [String] Content to remember
- **`@param`** `tags` [Array<String>] Manual tags to assign
- **`@param`** `metadata` [Hash] Metadata for the node
- **`@param`** `status` [String, Symbol] epistemic status of a new node (HTM::Epistemics::STATUSES)
- **`@raise`** [HTM::RejectedError] in write_gate.mode strict, before any step runs
- **`@return`** [Integer] Node ID of the created memory

### `execution_plan()` <a id="method-i-execution_plan"></a> <a id="execution_plan-instance_method"></a>
Get execution plan
- **`@return`** [String] Execution plan description

### `initialize(htm, concurrency: :auto)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
Initialize the remember workflow
- **`@param`** `htm` [HTM] HTM instance for the robot
- **`@param`** `concurrency` [Symbol] Concurrency model (:auto, :threads, :async)
- **`@return`** [RememberWorkflow] a new instance of RememberWorkflow

### `to_mermaid()` <a id="method-i-to_mermaid"></a> <a id="to_mermaid-instance_method"></a>
Get visualization of the workflow as Mermaid diagram
- **`@return`** [String] Mermaid diagram source
