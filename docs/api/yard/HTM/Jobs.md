# Module HTM::Jobs <a id="module-HTM-Jobs"></a>

|  |  |
| --- | --- |
| **Defined in** | lib/htm/jobs/runner.rb, lib/htm/jobs/node_lookup.rb, lib/htm/jobs/llm_call_timer.rb, lib/htm/jobs/sidekiq_runner.rb, lib/htm/jobs/failure_logging.rb, lib/htm/jobs/active_job_runner.rb, lib/htm/jobs/generate_tags_job.rb, lib/htm/jobs/generate_entities_job.rb, lib/htm/jobs/generate_embedding_job.rb, lib/htm/jobs/generate_propositions_job.rb, lib/htm/jobs/generate_relationships_job.rb |

HTM's background jobs (embeddings, tags, propositions, relationships)

## Constants
### `MAX_EDGES_PER_NODE` <a id="constant-MAX_EDGES_PER_NODE"></a> <a id="MAX_EDGES_PER_NODE-constant"></a>
Most entity edges stored per node, highest weight first (see
GenerateRelationshipsJob)

### `MIN_WEIGHT_THRESHOLD` <a id="constant-MIN_WEIGHT_THRESHOLD"></a> <a id="MIN_WEIGHT_THRESHOLD-constant"></a>
Edges lighter than this are not stored (see GenerateRelationshipsJob)
