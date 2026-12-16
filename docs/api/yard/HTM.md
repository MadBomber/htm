# Class HTM <a id="class-HTM"></a>

|  |  |
| --- | --- |
| **Inherits** | Object |
| **Includes** | [HTM::EntityMemory](HTM/EntityMemory.md), [HTM::FileMemory](HTM/FileMemory.md), [HTM::HygieneMemory](HTM/HygieneMemory.md), [HTM::KnowledgeMemory](HTM/KnowledgeMemory.md), [HTM::ProfileMemory](HTM/ProfileMemory.md) |
| **Defined in** | lib/htm.rb, lib/htm/config.rb, lib/htm/errors.rb, lib/htm/robots.rb, lib/htm/hygiene.rb, lib/htm/profile.rb, lib/htm/railtie.rb, lib/htm/version.rb, lib/htm/database.rb, lib/htm/tag_tree.rb, lib/htm/timeline.rb, lib/htm/migration.rb, lib/htm/node_view.rb, lib/htm/telemetry.rb, lib/htm/timeframe.rb, lib/htm/epistemics.rb, lib/htm/event_time.rb, lib/htm/models/tag.rb, lib/htm/node_merge.rb, lib/htm/recall_log.rb, lib/htm/write_gate.rb, lib/htm/entity_text.rb, lib/htm/file_memory.rb, lib/htm/job_adapter.rb, lib/htm/jobs/runner.rb, lib/htm/models/node.rb, lib/htm/query_cache.rb, lib/htm/robot_group.rb, lib/htm/robots/team.rb, lib/htm/sql_builder.rb, lib/htm/tag_service.rb, lib/htm/entity_scope.rb, lib/htm/models/robot.rb, lib/htm/robots/tools.rb, lib/htm/class_methods.rb, lib/htm/entity_lookup.rb, lib/htm/entity_memory.rb, lib/htm/models/entity.rb, lib/htm/observability.rb, lib/htm/profile/rules.rb, lib/htm/sequel_config.rb, lib/htm/config/builder.rb, lib/htm/config/readers.rb, lib/htm/entity_service.rb, lib/htm/hygiene_memory.rb, lib/htm/near_duplicate.rb, lib/htm/profile/writer.rb, lib/htm/profile_memory.rb, lib/htm/robots/actions.rb, lib/htm/search_filters.rb, lib/htm/startup_prompt.rb, lib/htm/working_memory.rb, lib/htm/circuit_breaker.rb, lib/htm/config/coercion.rb, lib/htm/config/database.rb, lib/htm/entity_resolver.rb, lib/htm/input_validator.rb, lib/htm/models/node_tag.rb, lib/htm/node_enrichment.rb, lib/htm/profile/context.rb, lib/htm/profile/sources.rb, lib/htm/request_options.rb, lib/htm/config/validator.rb, lib/htm/enrichment_stamp.rb, lib/htm/entity_agreement.rb, lib/htm/jobs/node_lookup.rb, lib/htm/knowledge_memory.rb, lib/htm/long_term_memory.rb, lib/htm/models/node_link.rb, lib/htm/robots/neighbors.rb, lib/htm/embedding_service.rb, lib/htm/models/recall_log.rb, lib/htm/models/robot_node.rb, lib/htm/robots/node_brief.rb, lib/htm/robots/supervisor.rb, lib/htm/entity_propagation.rb, lib/htm/loaders/chunk_sync.rb, lib/htm/models/file_source.rb, lib/htm/models/node_entity.rb, lib/htm/write_gate/secrets.rb, lib/htm/write_gate/signals.rb, lib/htm/jobs/llm_call_timer.rb, lib/htm/jobs/sidekiq_runner.rb, lib/htm/models/entity_alias.rb, lib/htm/proposition_context.rb, lib/htm/proposition_service.rb, lib/htm/robots/entity_brief.rb, lib/htm/robots/entity_names.rb, lib/htm/robots/node_reviews.rb, lib/htm/timeframe_extractor.rb, lib/htm/entity_disambiguator.rb, lib/htm/integrations/sinatra.rb, lib/htm/jobs/failure_logging.rb, lib/htm/models/profile_entry.rb, lib/htm/robots/profile_brief.rb, lib/htm/working_memory/entry.rb, lib/htm/working_memory/store.rb, lib/htm/robots/entity_actions.rb, lib/htm/jobs/active_job_runner.rb, lib/htm/jobs/generate_tags_job.rb, lib/htm/robot_group/cache_sync.rb, lib/htm/robot_group/membership.rb, lib/htm/robots/profile_actions.rb, lib/htm/robots/teams/archivist.rb, lib/htm/working_memory_channel.rb, lib/htm/loaders/markdown_loader.rb, lib/htm/config/ruby_llm_settings.rb, lib/htm/loaders/markdown_chunker.rb, lib/htm/models/node_relationship.rb, lib/htm/robots/teams/tag_curator.rb, lib/htm/robots/teams/consolidator.rb, lib/htm/jobs/generate_entities_job.rb, lib/htm/loaders/frontmatter_people.rb, lib/htm/jobs/generate_embedding_job.rb, lib/htm/robots/teams/entity_curator.rb, lib/htm/robots/teams/profile_keeper.rb, lib/htm/timeframe_extractor/weekend.rb, lib/htm/workflows/remember_workflow.rb, lib/htm/timeframe_extractor/unit_span.rb, lib/htm/jobs/generate_propositions_job.rb, lib/htm/long_term_memory/entity_rarity.rb, lib/htm/long_term_memory/hybrid_search.rb, lib/htm/long_term_memory/vector_search.rb, lib/htm/jobs/generate_relationships_job.rb, lib/htm/long_term_memory/tag_operations.rb, lib/htm/long_term_memory/fulltext_search.rb, lib/htm/long_term_memory/node_operations.rb, lib/htm/long_term_memory/relevance_scorer.rb, lib/htm/long_term_memory/robot_operations.rb, lib/htm/robot_group/working_memory_ledger.rb, lib/htm/long_term_memory/search_explanation.rb, lib/htm/robots/teams/contradiction_detector.rb |

HTM (Hierarchical Temporal Memory): memory management for LLM robots (see
lib/htm.rb). This file adds its Sequel connection.

## Constants
### `MAX_ARRAY_SIZE` <a id="constant-MAX_ARRAY_SIZE"></a> <a id="MAX_ARRAY_SIZE-constant"></a>
Not documented.

### `MAX_KEY_LENGTH` <a id="constant-MAX_KEY_LENGTH"></a> <a id="MAX_KEY_LENGTH-constant"></a>
Validation constants

### `MAX_VALUE_LENGTH` <a id="constant-MAX_VALUE_LENGTH"></a> <a id="MAX_VALUE_LENGTH-constant"></a>
1MB

### `TRANSITIONS` <a id="constant-TRANSITIONS"></a> <a id="TRANSITIONS-constant"></a>
Kinds of change remember(supersedes:) and the contradiction detector record

### `VALID_RECALL_STRATEGIES` <a id="constant-VALID_RECALL_STRATEGIES"></a> <a id="VALID_RECALL_STRATEGIES-constant"></a>
Not documented.

### `VERSION` <a id="constant-VERSION"></a> <a id="VERSION-constant"></a>
Not documented.

## Attributes
### `long_term_memory` [R] <a id="attribute-i-long_term_memory"></a> <a id="long_term_memory-instance_method"></a>
Returns the value of attribute long_term_memory.

### `robot_id` [R] <a id="attribute-i-robot_id"></a> <a id="robot_id-instance_method"></a>
Returns the value of attribute robot_id.

### `robot_name` [R] <a id="attribute-i-robot_name"></a> <a id="robot_name-instance_method"></a>
Returns the value of attribute robot_name.

### `working_memory` [R] <a id="attribute-i-working_memory"></a> <a id="working_memory-instance_method"></a>
Returns the value of attribute working_memory.

## Public Class Methods
### `config()` <a id="method-c-config"></a> <a id="config-class_method"></a>
Also known as: [`configuration`](#method-c-configuration)

Get current configuration (singleton)
- **`@return`** [HTM::Config]

### `configuration()` <a id="method-c-configuration"></a> <a id="configuration-class_method"></a>
Get current configuration (singleton) Alias for backward compatibility
- **`@return`** [HTM::Config]

### `configure()` <a id="method-c-configure"></a> <a id="configure-class_method"></a>
Configure HTM
- **`@yield`** [config] Configuration object
- **`@yieldparam`** `config` [HTM::Config]

**@example Custom configuration**
```ruby
HTM.configure do |config|
  config.embedding_generator = ->(text) { MyEmbedder.embed(text) }
  config.tag_extractor = ->(text, ontology) { MyTagger.extract(text, ontology) }
end
```

**@example Default configuration**
```ruby
HTM.configure  # Uses RubyLLM defaults
```

### `count_tokens(text)` <a id="method-c-count_tokens"></a> <a id="count_tokens-class_method"></a>
Count tokens using configured counter
- **`@param`** `text` [String] Text to count tokens for
- **`@return`** [Integer] Token count

### `db()` <a id="method-c-db"></a> <a id="db-class_method"></a>
Convenience method to access the database connection
- **`@return`** [Sequel::Database]

### `development?()` <a id="method-c-development-3F"></a> <a id="development?-class_method"></a>
Check if running in development environment
- **`@return`** [Boolean]

### `embed(text)` <a id="method-c-embed"></a> <a id="embed-class_method"></a>
Generate embedding using EmbeddingService
- **`@param`** `text` [String] Text to embed
- **`@return`** [Array<Float>] Embedding vector as returned by the provider

### `env()` <a id="method-c-env"></a> <a id="env-class_method"></a>
Get current environment
- **`@return`** [String] Current environment name

### `extract_entities(text, existing_entities: {})` <a id="method-c-extract_entities"></a> <a id="extract_entities-class_method"></a>
Extract named entity mentions using EntityService (nothing is stored)
- **`@param`** `text` [String] Text to analyze
- **`@param`** `existing_entities` [Hash{String => Array<String>}] Known entity names by type, for context
- **`@return`** [Array<Hash>] { text:, type:, canonical_name:, confidence:, start_offset:, end_offset: }

### `extract_propositions(text, **context)` <a id="method-c-extract_propositions"></a> <a id="extract_propositions-class_method"></a>
Extract propositions using PropositionService (nothing is stored)
- **`@param`** `text` [String] Text to analyze
- **`@param`** `context` [Hash] What is known about the text, all optional:
preceding_context: (the text just before it, e.g. the earlier turns of
a conversation; used to resolve references only), observed_on: (the
date it is from; relative time phrases are rewritten from it),
speaker: (who said it), existing: (propositions already stored)
- **`@return`** [Array<String>] Extracted atomic propositions

**@example A conversation turn, with the turns before it**
```ruby
HTM.extract_propositions("We did that yesterday, it broke the export.",
                         preceding_context: "Assistant: You could move the invoices to the new API.",
                         observed_on: Date.new(2026, 12, 15), speaker: "user")
```

### `extract_tags(text, existing_ontology: [])` <a id="method-c-extract_tags"></a> <a id="extract_tags-class_method"></a>
Extract tags using TagService
- **`@param`** `text` [String] Text to analyze
- **`@param`** `existing_ontology` [Array<String>] Sample of existing tags for context
- **`@return`** [Array<String>] Extracted and validated tag names

### `logger()` <a id="method-c-logger"></a> <a id="logger-class_method"></a>
Get configured logger
- **`@return`** [Logger] Configured logger instance

### `production?()` <a id="method-c-production-3F"></a> <a id="production?-class_method"></a>
Check if running in production environment
- **`@return`** [Boolean]

### `reset_configuration!()` <a id="method-c-reset_configuration-21"></a> <a id="reset_configuration!-class_method"></a>
Reset configuration to defaults

### `startup_prompt(robot_name: nil, user: ENV.fetch('USER', nil), channel: :api)` <a id="method-c-startup_prompt"></a> <a id="startup_prompt-class_method"></a>
System prompt telling a robot how to use HTM as its long-term memory
- **`@param`** `robot_name` [String, nil] The robot's name
- **`@param`** `user` [String, nil] The person the robot works with (default: $USER)
- **`@param`** `channel` [Symbol] :api (Ruby) or :mcp (adds the MCP tool guidance)
- **`@return`** [String]
- **`@see`** `HTM::StartupPrompt`

### `test?()` <a id="method-c-test-3F"></a> <a id="test?-class_method"></a>
Check if running in test environment
- **`@return`** [Boolean]

## Public Instance Methods
### `add_entity(node_id, name, type:)` <a id="method-i-add_entity"></a> <a id="add_entity-instance_method"></a>
Record that a node mentions an entity (created when memory does not know it).
The link reaches the node's propositions that name it.
- **`@param`** `node_id` [Integer] the node
- **`@param`** `name` [String] the entity's name or alias
- **`@param`** `type` [String, Symbol] its type (one of HTM.config.entity_types)
- **`@raise`** [ValidationError] for a node_id that is not a positive Integer
- **`@raise`** [NotFoundError] when there is no such node
- **`@raise`** [EntityError] for a blank name or a type that is not configured
- **`@return`** [Hash] the entity as { id:, name:, type: }

**`@example`**
```ruby
htm.add_entity(42, "Alice Chen", type: :person)
```

### `alias_entity(name, alias_text)` <a id="method-i-alias_entity"></a> <a id="alias_entity-instance_method"></a>
Record another name for an entity
- **`@param`** `name` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `alias_text` [String] the other name
- **`@raise`** [ValidationError] for a blank alias
- **`@raise`** [NotFoundError, EntityError] as for #entity, and when the alias is
another entity's name (merge the two instead)
- **`@return`** [Hash] the entity's summary (see #entity)

**`@example`**
```ruby
htm.alias_entity("Alice Chen", "Dr. Chen")
```

### `clear_working_memory()` <a id="method-i-clear_working_memory"></a> <a id="clear_working_memory-instance_method"></a>
Clear all nodes from working memory

Marks all nodes as evicted from working memory (in database) and clears the
in-memory cache. Nodes remain in long-term memory.
- **`@return`** [Integer] Number of nodes cleared from working memory

**`@example`**
```ruby
htm.clear_working_memory  # => 5
```

### `confirm(node_id, evidence:, reason: nil, confidence: nil)` <a id="method-i-confirm"></a> <a id="confirm-instance_method"></a>
Confirm a memory: upgrade it to asserted on the strength of other memories.
Each evidence node gets a confirms link to it that keeps the status it had
before.
- **`@param`** `node_id` [Integer] the active node to confirm
- **`@param`** `evidence` [Integer, Array<Integer>] nodes that confirm it (at least one)
- **`@param`** `reason` [String, nil] why the evidence settles it
- **`@param`** `confidence` [Float, nil] the node's new confidence (unchanged when nil)
- **`@raise`** [ValidationError] without evidence, or for unknown evidence or a bad confidence
- **`@raise`** [NotFoundError] when the node is not active
- **`@return`** [Hash] { node_id:, epistemic_status:, prior_status:, confidence:, evidence: }

**`@example`**
```ruby
htm.confirm(88, evidence: 91, reason: "Alice said so herself")
```

### `delete_entity(name_or_id, type: nil)` <a id="method-i-delete_entity"></a> <a id="delete_entity-instance_method"></a>
Delete an entity nothing mentions: a leftover of a correction, or a mistake. A
soft delete: its row, aliases and the mentions soft-deleted nodes have of it
stay stored, and no lookup finds it any more.
- **`@param`** `name_or_id` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `type` [String, Symbol, nil] entity type, for a name several types share
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@raise`** [EntityError] when active nodes still mention it (#forget_entity or
#remove_entity first), other entities are merged into it (#unmerge_entity first),
or it has a profile (#profile_remove its entries first)
- **`@return`** [Hash] the entity's summary (see #entity) as it was

**`@example`**
```ruby
htm.delete_entity("Mercury", type: :person)
```

### `entities(type: nil, limit: 20, unmentioned: false)` <a id="method-i-entities"></a> <a id="entities-instance_method"></a>
The entities memory mentions most
- **`@param`** `type` [String, Symbol, Array, nil] only entities of these types
- **`@param`** `limit` [Integer] entities at most
- **`@param`** `unmentioned` [Boolean] list instead the entities no active node mentions
(under any name merged into them), by name: the ones #delete_entity can remove
- **`@raise`** [ValidationError] for a limit that is not a positive Integer
- **`@return`** [Array<Hash>] entity summaries (see #entity), most mentioned first;
entities no active node mentions are left out

**`@example`**
```ruby
htm.entities(type: :person, limit: 5).map { [it[:name], it[:mention_count]] }
htm.entities(unmentioned: true).map { it[:name] }
```

### `entity(name_or_id, type: nil)` <a id="method-i-entity"></a> <a id="entity-instance_method"></a>
One entity: its names, how often and when memory mentions it
- **`@param`** `name_or_id` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `type` [String, Symbol, nil] entity type, for a name several types share
- **`@raise`** [NotFoundError] when memory knows no such entity
- **`@raise`** [EntityError] when the name stands for several entities
- **`@return`** [Hash] { id:, name:, type:, description:, aliases:, mention_count:, first_seen_at:, last_seen_at: }
where aliases are its other names (its aliases, and the names and aliases merged
into it) and the two dates are Times (nil when no active node mentions it)

**`@example`**
```ruby
htm.entity("Dr. Chen") # => { id: 7, name: "Alice Chen", type: "person", aliases: ["Dr. Chen"], ... }
```

### `entity_nodes(name, as_of: nil, timeframe: nil, limit: 20)` <a id="method-i-entity_nodes"></a> <a id="entity_nodes-instance_method"></a>
The active nodes that mention an entity, latest event first
- **`@param`** `name` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `as_of` [Time, Date, String, nil] only nodes whose state was true at that moment
- **`@param`** `timeframe` [nil, Range, Array<Range>, Date, Time, String] only nodes that happened then
- **`@param`** `limit` [Integer] nodes at most
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@raise`** [ValidationError] for an invalid limit, as_of or timeframe
- **`@return`** [Array<HTM::Models::Node>]

**`@example`**
```ruby
htm.entity_nodes("Alice Chen", as_of: "2025-01-01").map(&:content)
```

### `entity_report(name)` <a id="method-i-entity_report"></a> <a id="entity_report-instance_method"></a>
What memory holds about an entity
- **`@param`** `name` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@return`** [Hash] { entity:, counts:, related:, nodes: } (see Facts.report)

**`@example`**
```ruby
report = htm.entity_report("Alice Chen")
report[:counts] # => { nodes: 12, deleted_nodes: 1, mentions: 15 }
```

### `first_mention(topic, strategy: :fulltext, limit: 50, timeframe: nil)` <a id="method-i-first_mention"></a> <a id="first_mention-instance_method"></a>
When was something first mentioned, and can memory establish it?

Searches for `topic` and judges the matches: direct evidence is asserted or
extracted with a known event time, everything else is indirect. The first
mention is established only when no indirect evidence points earlier than the
earliest direct match.

A topic that is the name or an alias of one entity memory knows is answered
from the entity index instead of a search: the matches are the earliest nodes
mentioning the entity under any name, and the answer says which entity it took
the topic for. A topic is free text: a number in it ("2024") is a word to
search for, never an entity id.
- **`@param`** `topic` [String] what to look for
- **`@param`** `strategy` [Symbol] search strategy (:fulltext, :vector, :hybrid); unused for an entity
- **`@param`** `limit` [Integer] matches to judge at most
- **`@param`** `timeframe` [Object, nil] optional time filter (as for recall)
- **`@raise`** [ValidationError] for an empty topic or an invalid option
- **`@return`** [Hash] { topic:, entity:, established:, earliest_direct:, earlier_indirect:, earliest_known:, matches: }
(see HTM::Epistemics.first_mention); entity is { id:, name:, type: }, or nil for a searched topic

**`@example`**
```ruby
answer = htm.first_mention("Alice moved to Berlin")
answer[:established] ? answer[:earliest_direct][:at] : answer[:earlier_indirect]
```

**@example When did we first hear of an entity?**
```ruby
htm.first_mention("Globex")[:earliest_known]
```

### `forget(node_id, soft: true, confirm: nil)` <a id="method-i-forget"></a> <a id="forget-instance_method"></a>
Forget a memory node (soft delete by default, permanent delete requires
confirmation)

By default, performs a soft delete (sets deleted_at timestamp). The node
remains in the database but is excluded from queries. Use soft: false with
confirm: :confirmed for permanent deletion.
- **`@param`** `node_id` [Integer] ID of the node to delete
- **`@param`** `soft` [Boolean] If true (default), soft delete; if false, permanent delete
- **`@param`** `confirm` [Symbol] Must be :confirmed to proceed with permanent deletion
- **`@raise`** [HTM::ValidationError] if node_id is not a positive Integer
- **`@raise`** [ArgumentError] if permanent deletion requested without confirmation
- **`@raise`** [HTM::NotFoundError] if node doesn't exist
- **`@return`** [Boolean] true if deleted

**@example Soft delete (recoverable)**
```ruby
htm.forget(node_id)
htm.forget(node_id, soft: true)
```

**@example Permanent delete (requires confirmation)**
```ruby
htm.forget(node_id, soft: false, confirm: :confirmed)
```

### `forget_content(content_substring, soft: true, confirm: nil)` <a id="method-i-forget_content"></a> <a id="forget_content-instance_method"></a>
Forget all nodes whose content includes the given string

Performs a soft delete on all matching nodes. The nodes remain in the database
but are excluded from queries. Use case-insensitive LIKE matching.
- **`@param`** `content_substring` [String] Substring to search for in node content
- **`@param`** `soft` [Boolean] If true (default), soft delete; if false, permanent delete
- **`@param`** `confirm` [Symbol] Must be :confirmed to proceed with permanent deletion
- **`@raise`** [ArgumentError] if content_substring is blank
- **`@raise`** [ArgumentError] if permanent deletion requested without confirmation
- **`@return`** [Array<Integer>] Array of node IDs that were deleted

**@example Soft delete all nodes containing "deprecated"**
```ruby
htm.forget_content("deprecated")
# => [42, 56, 78]  # IDs of deleted nodes
```

**@example Permanent delete all nodes containing "test data"**
```ruby
htm.forget_content("test data", soft: false, confirm: :confirmed)
```

### `forget_entity(name, confirm: nil)` <a id="method-i-forget_entity"></a> <a id="forget_entity-instance_method"></a>
Forget an entity: soft-delete every active node that mentions it, and every
entry of its profile. HTM#restore brings a node back, and its mentions with
it; #profile_restore brings a profile entry back. The entity's own row (name
and aliases) stays, with nothing active mentioning it.
- **`@param`** `name` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `confirm` [Symbol] must be :confirmed
- **`@raise`** [ArgumentError] without confirm: :confirmed
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@return`** [Array<Integer>] ids of the nodes soft-deleted

**`@example`**
```ruby
ids = htm.forget_entity("Alice Chen", confirm: :confirmed)
ids.each { htm.restore(it) }   # undo
```

### `hygiene_audit()` <a id="method-i-hygiene_audit"></a> <a id="hygiene_audit-instance_method"></a>
List the active nodes the write gate objects to. Read-only.
- **`@param`** `options` [Hash] threshold:, limit:, after_id:, batch_size:, stamped_only:
(see HTM::Hygiene.audit)
- **`@return`** [Hash] { scanned:, last_id:, candidates: } where a candidate is
{ node_id:, score:, reasons:, secrets:, action:, preview: }; action is :remove
for noise and :review for a node that holds a secret

**`@example`**
```ruby
report = htm.hygiene_audit
report[:candidates].count { it[:action] == :review }  # nodes with a credential to rotate
```

**@example Only what warn mode flagged, without scoring anything again**
```ruby
htm.hygiene_audit(stamped_only: true)
```

### `hygiene_clean(candidates, confirm: nil, threshold: HTM.config.write_gate_noise_threshold)` <a id="method-i-hygiene_clean"></a> <a id="hygiene_clean-instance_method"></a>
Soft-delete the noise among `candidates`. A dry run unless confirmed.

Every node is scored again first. A node that holds a secret is never removed:
it is returned under :secrets for a person, because removing it would hide the
fact that a credential needs rotating. A node that is not active, or no longer
scores as noise, is skipped. Removal is HTM#forget's soft delete, so
HTM#restore undoes it.
- **`@param`** `candidates` [Array<Integer, Hash>] node ids, or the candidates of #hygiene_audit
- **`@param`** `confirm` [Symbol, nil] :confirmed to remove; anything else is a dry run
- **`@param`** `threshold` [Float] noise score a node needs to be removed
(default: write_gate.noise_threshold)
- **`@raise`** [ValidationError] for an entry that is not a node id or a candidate
- **`@return`** [Hash] { dry_run:, remove: [candidate], removed: [node_id], secrets: [candidate],
skipped: [{ node_id:, reason: }] }; removed is empty on a dry run

**`@example`**
```ruby
plan = htm.hygiene_clean(report[:candidates])            # dry run
htm.hygiene_clean(report[:candidates], confirm: :confirmed)
```

### `initialize(working_memory_size: 128_000, robot_name: nil, db_config: nil, db_cache_size: 1000, db_cache_ttl: 300)` <a id="method-i-initialize"></a> <a id="initialize-instance_method"></a>
Initialize a new HTM instance

The connection pool and its session settings are shared by every HTM instance
in the process; set them with database.pool_size, database.timeout and
database.statement_timeout (HTM.configure or HTM_DATABASE__* env vars).
- **`@param`** `working_memory_size` [Integer] Maximum tokens for working memory
- **`@param`** `robot_name` [String, nil] Human-readable name for this robot (auto-generated if nil)
- **`@param`** `db_config` [Hash, nil] Database configuration (uses ENV['HTM_DATABASE__URL'] if nil)
- **`@param`** `db_cache_size` [Integer] Number of database query results to cache (0 disables)
- **`@param`** `db_cache_ttl` [Integer] Database cache TTL in seconds
- **`@return`** [HTM] a new instance of HTM

### `load_directory(path, pattern: '**/*.md', force: false)` <a id="method-i-load_directory"></a> <a id="load_directory-instance_method"></a>
Load all matching files from a directory into long-term memory
- **`@param`** `path` [String] Directory path
- **`@param`** `pattern` [String] Glob pattern
- **`@param`** `force` [Boolean] Force re-sync even if unchanged
- **`@return`** [Array<Hash>] Results for each file

**@example Load all markdown files recursively**
```ruby
results = htm.load_directory('/path/to/docs')
```

**@example Load only top-level markdown files**
```ruby
results = htm.load_directory('/path/to/docs', pattern: '*.md')
```

### `load_file(path, force: false)` <a id="method-i-load_file"></a> <a id="load_file-instance_method"></a>
Load a single file into long-term memory

Reads a text-based file (starting with markdown), chunks it by paragraph, and
stores each chunk as a node. YAML frontmatter is parsed and stored on the file
source (HTM::Models::FileSource#frontmatter), not in chunk text.
- **`@param`** `path` [String] Path to file
- **`@param`** `force` [Boolean] Force re-sync even if mtime unchanged
- **`@return`** [Hash] Result with keys:
- :file_path [String] Absolute path to file
- :chunks_created [Integer] Number of new chunks created
- :chunks_updated [Integer] Number of existing chunks updated
- :chunks_deleted [Integer] Number of chunks soft-deleted
- :skipped [Boolean] True if file was unchanged and skipped

**@example Load a markdown file**
```ruby
result = htm.load_file('/path/to/doc.md')
# => { file_path: '/path/to/doc.md', chunks_created: 5, ... }
```

**@example Force re-sync even if unchanged**
```ruby
result = htm.load_file('/path/to/doc.md', force: true)
```

### `merge_entities(name, into:)` <a id="method-i-merge_entities"></a> <a id="merge_entities-instance_method"></a>
Merge one entity into another: its name, aliases, mentions and profile entries
count for the target from now on. Nothing is rewritten, so #unmerge_entity
undoes it. The target's profile lists its own entries first; when the two
profiles together hold more than profile.max_entries, the entries past the
limit are kept, marked :over_limit and left out of contexts until some are
removed (#profile).
- **`@param`** `name` [String, Integer, HTM::Models::Entity] the duplicate
- **`@param`** `into` [String, Integer, HTM::Models::Entity] the entity that stays
- **`@raise`** [NotFoundError, EntityError] as for #entity, and when both are the same entity
- **`@return`** [Hash] the target's summary (see #entity)

**`@example`**
```ruby
htm.merge_entities("A. Chen", into: "Alice Chen")
```

### `nodes_from_file(file_path)` <a id="method-i-nodes_from_file"></a> <a id="nodes_from_file-instance_method"></a>
Get all nodes loaded from a specific file
- **`@param`** `file_path` [String] Path to the source file
- **`@return`** [Array<HTM::Models::Node>] Nodes from this file, ordered by chunk_position

**`@example`**
```ruby
nodes = htm.nodes_from_file('/path/to/doc.md')
nodes.each { |node| puts node.content }
```

### `profile(entity, type: nil, removed: false)` <a id="method-i-profile"></a> <a id="profile-instance_method"></a>
An entity's profile
- **`@param`** `entity` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `type` [String, Symbol, nil] entity type, for a name several types share
- **`@param`** `removed` [Boolean] also list the entries removed from the profile, under :removed
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@return`** [Hash] { entity: { id:, name:, type: }, entries: [entry], limits: { max_entries:,
max_entry_length: }, counts: { entries:, active:, unsupported:, over_limit:, room: } }; an
entry is { id:, entity_id:, kind:, content:, source_node_ids:, forgotten_source_ids:,
status:, robot_id:, created_at:, updated_at: } with status :active, :unsupported (none of
its sources is an active node) or :over_limit (past max_entries); only :active entries
go into a context. The entity's own entries come first, then those of entities merged into it.

**`@example`**
```ruby
htm.profile("Maria Okafor")[:entries].map { [it[:kind], it[:content]] }
```

### `profile_add(entity, kind:, content:, sources: [], type: nil)` <a id="method-i-profile_add"></a> <a id="profile_add-instance_method"></a>
Add an entry to an entity's profile
- **`@param`** `entity` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `kind` [String, Symbol] identity, attribute, relationship or instruction
- **`@param`** `content` [String] the statement: true for months, stated and not guessed,
written with names and not pronouns; stored on one line
- **`@param`** `sources` [Array<Integer>] ids of the nodes it comes from; an instruction
needs at least one (it is recorded only when it was explicitly given)
- **`@param`** `type` [String, Symbol, nil] entity type, for a name several types share
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@raise`** [ProfileError] when the write breaks a rule: unknown kind, empty or too long
content, full profile, duplicate, unknown source, instruction without a source
- **`@return`** [Hash] the entry (see #profile)

**`@example`**
```ruby
node_id = htm.remember("Maria asked for measurements in metric units, always")
htm.profile_add("Maria Okafor", kind: :instruction, content: "Give measurements in metric units", sources: [node_id])
```

### `profile_context(entity, max_tokens: nil, type: nil)` <a id="method-i-profile_context"></a> <a id="profile_context-instance_method"></a>
An entity's profile as the text that goes at the head of a context: one header
line, then one line per active entry, by kind. To get it together with the
memories in working memory, pass the entity to WorkingMemory#assemble_context
as profile:.
- **`@param`** `entity` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `max_tokens` [Integer, nil] cut to whole entries that fit; nil for no limit
- **`@param`** `type` [String, Symbol, nil] entity type, for a name several types share
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@return`** [String] empty when the profile has no active entry

**`@example`**
```ruby
htm.profile_context("Maria Okafor")
# => "Profile of Maria Okafor (person), recalled from memory:\n- IDENTITY: Maria Okafor is ..."
htm.working_memory.assemble_context(strategy: :balanced, profile: "Maria Okafor")
```

### `profile_edit(entry_id, content: nil, kind: nil, sources: nil)` <a id="method-i-profile_edit"></a> <a id="profile_edit-instance_method"></a>
Change an entry of a profile. What is not given stays as it is.
- **`@param`** `entry_id` [Integer] the entry's id (see #profile)
- **`@param`** `content` [String, nil] the new statement
- **`@param`** `kind` [String, Symbol, nil] the new kind
- **`@param`** `sources` [Array<Integer>, nil] the nodes it comes from, replacing the stored ones
- **`@raise`** [ValidationError] for an entry_id that is not a positive Integer
- **`@raise`** [NotFoundError] when no profile holds such an entry
- **`@raise`** [ProfileError] as for #profile_add
- **`@return`** [Hash] the entry (see #profile)

**`@example`**
```ruby
htm.profile_edit(12, content: "Maria Okafor is a structural engineer in Abuja", sources: [88])
```

### `profile_remove(entry_id)` <a id="method-i-profile_remove"></a> <a id="profile_remove-instance_method"></a>
Remove an entry from its profile. A soft delete: #profile_restore undoes it.
- **`@param`** `entry_id` [Integer] the entry's id (see #profile)
- **`@raise`** [ValidationError] for an entry_id that is not a positive Integer
- **`@raise`** [NotFoundError] when no profile holds such an entry
- **`@return`** [Hash] the entry as it was, with status :removed

**`@example`**
```ruby
htm.profile_remove(12)
```

### `profile_restore(entry_id)` <a id="method-i-profile_restore"></a> <a id="profile_restore-instance_method"></a>
Put a removed entry back into its profile
- **`@param`** `entry_id` [Integer] the entry's id (see #profile with removed: true)
- **`@raise`** [ValidationError] for an entry_id that is not a positive Integer
- **`@raise`** [NotFoundError] when there is no such entry, or its entity was deleted
- **`@raise`** [ProfileError] when the profile is full or already says the same
- **`@return`** [Hash] the entry (see #profile)

**`@example`**
```ruby
htm.profile_restore(12)
```

### `purge_deleted(older_than:, confirm: nil)` <a id="method-i-purge_deleted"></a> <a id="purge_deleted-instance_method"></a>
Permanently delete all soft-deleted nodes older than specified time
- **`@param`** `older_than` [Time, ActiveSupport::Duration] Purge nodes soft-deleted before this time
- **`@param`** `confirm` [Symbol] Must be :confirmed to proceed
- **`@raise`** [ArgumentError] if confirmation not provided
- **`@return`** [Integer] Number of nodes permanently deleted

**@example Purge nodes deleted more than 30 days ago**
```ruby
htm.purge_deleted(older_than: 30.days.ago, confirm: :confirmed)
```

**@example Purge nodes deleted before a specific date**
```ruby
htm.purge_deleted(older_than: Time.new(2024, 1, 1), confirm: :confirmed)
```

### `recall(topic, timeframe: nil, limit: 20, strategy: :fulltext, with_relevance: false, query_tags: [], raw: false, metadata: {}, time_axis: :event, as_of: nil, include_history: false, status: nil, min_confidence: nil, entity: nil, entities: nil, entity_match: :any, entity_type: nil, explain: false)` <a id="method-i-recall"></a> <a id="recall-instance_method"></a>
Recall memories from a timeframe and topic

While recall_log.enabled is set (it is off by default), each recall is also
written to the recall log: the query, its options, this robot and the returned
node ids with their scores, never their content. Read it with
HTM::RecallLog.recent and HTM::RecallLog.for_node.
- **`@param`** `topic` [String] Topic to search for (required)
- **`@param`** `timeframe` [nil, Range, Array<Range>, Date, DateTime, Time, String, Symbol] Time filter
- nil: No time filter (search all memories)
- Range: Time range (e.g., 7.days.ago..Time.now)
- Array<Range>: Multiple time windows (OR'd together)
- Date: Entire day
- DateTime/Time: Entire day containing that moment
- String: Natural language (e.g., "last week", "few days ago")
- :auto: Extract timeframe from topic query automatically
- **`@param`** `limit` [Integer] Maximum number of nodes to retrieve (default: 20)
- **`@param`** `strategy` [Symbol] Search strategy (:vector, :fulltext, :hybrid) (default: :fulltext)
- **`@param`** `with_relevance` [Boolean] Include dynamic relevance scores (default: false)
- **`@param`** `query_tags` [Array<String>] Tags to boost relevance (default: [])
- **`@param`** `raw` [Boolean] Return full node hashes (true) or just content strings (false) (default: false)
- **`@param`** `metadata` [Hash] Filter by metadata fields using JSONB containment (default: {})
- **`@param`** `time_axis` [Symbol] Which time the timeframe reads: :event (default; when the
memory happened, matching any overlap with its span) or :recorded (when HTM stored it)
- **`@param`** `as_of` [Time, Date, String, nil] Only memories whose state was true at that moment
(valid_from/occurred_at at or before it, valid_until after it or unset)
- **`@param`** `include_history` [Boolean] Follow each match with the earlier states it replaced
- **`@param`** `status` [String, Symbol, Array, nil] Only memories with these epistemic statuses
(e.g. [:asserted, :extracted] for direct evidence only)
- **`@param`** `min_confidence` [Float, nil] Only memories at least this confident (unrated counts as 1.0)
- **`@param`** `entity` [String, Integer, HTM::Models::Entity, nil] Only memories that mention this
entity: its name, an alias, its id or the record. Everything merged into it counts;
a name memory does not know matches nothing.
- **`@param`** `entities` [Array, nil] Only memories that mention these entities (with entity, if given)
- **`@param`** `entity_match` [Symbol] :any (default) of the entities, or :all of them
- **`@param`** `entity_type` [String, Symbol, Array, nil] Only memories that mention an entity of the
type(s); also the types an entity name is looked up in
- **`@param`** `explain` [Boolean] Add 'explain' to each result: its rank and raw score in each search
that found it, its RRF score (hybrid) and any later adjustment. Returns full node hashes,
as raw: true does. See HTM::LongTermMemory::SearchExplanation for the hash.
- **`@raise`** [ValidationError] for an invalid option value
- **`@return`** [Array<String>, Array<Hash>] Content strings (raw: false) or full node hashes (raw: true);
raw hashes include 'epistemic_status', 'confidence', 'evidence' and 'conflicts'

**@example Basic usage - no time filter (returns content strings)**
```ruby
memories = htm.recall("PostgreSQL")
# => ["PostgreSQL is great for time-series data", "PostgreSQL with TimescaleDB..."]
```

**@example With explicit timeframe**
```ruby
memories = htm.recall("PostgreSQL", timeframe: "last week")
memories = htm.recall("PostgreSQL", timeframe: Date.today)
memories = htm.recall("PostgreSQL", timeframe: 7.days.ago..Time.now)
```

**@example Auto-extract timeframe from query**
```ruby
memories = htm.recall("what did we discuss last week about PostgreSQL", timeframe: :auto)
# Extracts "last week" as timeframe, searches for "what did we discuss about PostgreSQL"
```

**@example Multiple time windows**
```ruby
memories = htm.recall("meetings", timeframe: [last_monday, last_friday])
```

**@example What was true at a moment**
```ruby
htm.recall("Alice lives in", as_of: "2025-01-01")
```

**@example When HTM recorded it, not when it happened**
```ruby
htm.recall("deploys", timeframe: "last week", time_axis: :recorded)
```

**@example Filter by metadata**
```ruby
memories = htm.recall("preferences", metadata: { source: "user" })
memories = htm.recall("decisions", metadata: { type: "architectural" })
```

**@example Direct evidence only**
```ruby
htm.recall("Alice", status: %i[asserted extracted], min_confidence: 0.8)
```

**@example Only memories about an entity**
```ruby
htm.recall("travel plans", entity: "Alice Chen")
htm.recall("contracts", entities: ["Globex", "Acme Corp"], entity_match: :all)
htm.recall("outages", entity_type: :service, timeframe: "last month")
```

**@example Why each memory was returned**
```ruby
htm.recall("pgvector index limits", strategy: :hybrid, explain: true).first['explain']
# => { 'strategy' => 'hybrid', 'rrf_score' => 0.0325, 'adjustments' => [],
#      'searches' => { 'fulltext' => { 'rank' => 2, 'score' => 1.06, 'score_name' => 'text_rank', 'rrf_term' => 0.0161 },
#                      'vector'   => { 'rank' => 1, 'score' => 0.83, 'score_name' => 'similarity', 'rrf_term' => 0.0164 } } }
```

### `related_entities(name, limit: 10)` <a id="method-i-related_entities"></a> <a id="related_entities-instance_method"></a>
The entities mentioned together with an entity
- **`@param`** `name` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `limit` [Integer] entities at most
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@raise`** [ValidationError] for a limit that is not a positive Integer
- **`@return`** [Array<Hash>] { id:, name:, type:, weight: } with weight the number of
active nodes mentioning both, heaviest first

**`@example`**
```ruby
htm.related_entities("Alice Chen") # => [{ id: 9, name: "Globex", type: "organization", weight: 4 }]
```

### `remember(content, tags: [], metadata: {}, occurred_at: nil, occurred_until: nil, valid_from: nil, valid_until: nil, supersedes: nil, reason: nil, transition: nil, status: :asserted, confidence: nil, evidence: nil, entities: [], gate: :all)` <a id="method-i-remember"></a> <a id="remember-instance_method"></a>
Remember new information

Stores content in long-term memory and adds it to working memory. Embeddings
and hierarchical tags are automatically extracted by LLM in the background.
- **`@param`** `content` [String] The information to remember (required, cannot be nil or empty)
- **`@param`** `tags` [Array<String>] Manual tags to assign (optional, in addition to auto-extracted tags)
- **`@param`** `metadata` [Hash] Arbitrary JSONB metadata
- **`@param`** `occurred_at` [Time, Date, String, nil] When the remembered event happened
(ISO8601 or natural language). Without it, HTM infers one from the content
("yesterday", "3 days ago", "March 3, 2025") when event_time.infer is on,
else uses the recording time.
- **`@param`** `occurred_until` [Time, Date, String, nil] End of the event, for a span
- **`@param`** `valid_from` [Time, Date, String, nil] When the stated state became true
(default: occurred_at)
- **`@param`** `valid_until` [Time, Date, String, nil] When the stated state stopped being true
- **`@param`** `supersedes` [Integer, Array<Integer>, nil] Active node(s) this memory replaces. Each
is retired (soft-deleted, its validity closed) and linked in the timeline, in the same
transaction as the new node.
- **`@param`** `reason` [String, nil] Why the superseded memories are wrong now
- **`@param`** `transition` [String, Symbol, nil] Kind of change: removed, restored or changed
- **`@param`** `status` [String, Symbol] How the content is known: asserted (default), extracted,
inferred or hypothesis. Applies to a new node only.
- **`@param`** `confidence` [Float, nil] Confidence in the content, 0.0 to 1.0. Applies to a new node only.
- **`@param`** `evidence` [Integer, Array<Integer>, nil] Node(s) the content rests on; each is linked
derived_from (also when the content was already stored)
- **`@param`** `entities` [Array<Hash>] Entities the caller knows the content mentions, each
{ name:, type: } (and surface_text:, when the content writes the entity another
way). They are linked at once, whatever entity.enabled says, and reach
the node's propositions. Extraction still runs when it is enabled: it adds the
entities the caller did not list, and a repeated link changes nothing.
- **`@param`** `gate` [Symbol] What the write gate examines when write_gate.mode is warn or strict:
:all (default), :secrets (secrets only, as for a file chunk) or :none
- **`@raise`** [RejectedError] in write_gate.mode strict, when the content is noise or holds a
secret; nothing is stored, sent to a provider or enqueued (see HTM::WriteGate)
- **`@raise`** [ValidationError] If content is nil, empty, or exceeds maximum size, a
superseded id is not an active node, an evidence id is unknown, the status
or confidence is invalid, or entities is not a list of { name:, type: }
- **`@raise`** [EntityError] for a blank entity name or a type that is not configured
- **`@return`** [Integer] Database ID of the memory node

**@example Remember with source**
```ruby
node_id = htm.remember("PostgreSQL is great for HTM")
```

**@example Remember with manual tags**
```ruby
node_id = htm.remember("Time-series data", tags: ["database:timescaledb"])
```

**@example Remember with metadata**
```ruby
node_id = htm.remember("User prefers dark mode", metadata: { source: "user", confidence: 0.95 })
```

**@example Remember something that happened earlier**
```ruby
htm.remember("Deployed v2 to production", occurred_at: "2026-03-03")
htm.remember("Alice moved to Berlin", valid_from: "2025-06-01")
```

**@example Replace an outdated memory, keeping it in the timeline**
```ruby
htm.remember("The API rate limit is 500 req/min", supersedes: 42,
             reason: "limit lowered", transition: :changed)
```

**@example Record a conclusion and what it rests on**
```ruby
htm.remember("Alice probably moved to Berlin", status: :inferred, confidence: 0.6, evidence: [12, 15])
```

**@example Name the entities the content is about**
```ruby
htm.remember("Kickoff with Globex", entities: [{ name: "Globex", type: :organization }])
```

### `remove_entity(node_id, name, type: nil)` <a id="method-i-remove_entity"></a> <a id="remove_entity-instance_method"></a>
Remove an entity from a node: every mention of it there, under any name. The
propositions extracted from the node lose the mentions they inherited from it,
unless another of their sources still mentions the entity.
- **`@param`** `node_id` [Integer] the node
- **`@param`** `name` [String, Integer, HTM::Models::Entity] name, alias, id or record
- **`@param`** `type` [String, Symbol, nil] entity type, for a name several types share
- **`@raise`** [ValidationError] for a node_id that is not a positive Integer
- **`@raise`** [NotFoundError, EntityError] as for #entity
- **`@return`** [Integer] mentions removed (0 when the node did not mention it)

**`@example`**
```ruby
htm.remove_entity(42, "Alice Chen")
```

### `restore(node_id)` <a id="method-i-restore"></a> <a id="restore-instance_method"></a>
Restore a soft-deleted memory node
- **`@param`** `node_id` [Integer] ID of the soft-deleted node to restore
- **`@raise`** [HTM::ValidationError] if node_id is not a positive Integer
- **`@raise`** [HTM::NotFoundError] if the node doesn't exist
- **`@raise`** [HTM::ValidationError] if the node isn't soft-deleted
- **`@return`** [Boolean] true if restored

**`@example`**
```ruby
htm.forget(node_id)        # Soft delete
htm.restore(node_id)       # Bring it back
```

### `timeline(subject = nil, entity: nil, strategy: :fulltext, limit: 5, max_depth: HTM::Timeline::MAX_DEPTH)` <a id="method-i-timeline"></a> <a id="timeline-instance_method"></a>
The history of a memory: the states it went through and the changes
(supersede, merge, archive) between them, oldest first

With entity: the timeline is the entity's: one history holding its latest
active nodes (HTM::EntityMemory::TIMELINE_NODES at most, under any of its
names) and the states those nodes replaced, in event-time order.
- **`@param`** `subject` [Integer, String, nil] a node id (any node in the history,
retired or not) or a query whose top matches seed the histories
- **`@param`** `entity` [String, Integer, HTM::Models::Entity, nil] instead of a subject:
the entity (name, alias, id or record) whose history to tell
- **`@param`** `strategy` [Symbol] search strategy for a query (:fulltext, :vector, :hybrid)
- **`@param`** `limit` [Integer] matches to seed from for a query
- **`@param`** `max_depth` [Integer] links to follow at most from each seed
- **`@raise`** [ValidationError] for an empty subject, both a subject and an entity, or an invalid option
- **`@raise`** [NotFoundError] for an unknown node id or entity
- **`@raise`** [EntityError] for an entity name several entities share
- **`@return`** [Array<Hash>] one { node_ids:, entries: } per distinct history (one in all
for an entity; none when nothing active mentions it); entries are the states and
transitions described in HTM::Timeline

**`@example`**
```ruby
htm.timeline("where does Alice live").first[:entries].each do |entry|
  puts entry[:type] == 'state' ? entry[:content] : "-- #{entry[:transition]}: #{entry[:reason]}"
end
```

**@example Everything about an entity, in the order it happened**
```ruby
htm.timeline(entity: "Alice Chen").first[:entries]
```

### `unload_file(file_path)` <a id="method-i-unload_file"></a> <a id="unload_file-instance_method"></a>
Unload a file (soft-delete all its chunks and remove source record in one
transaction)
- **`@param`** `file_path` [String] Path to the source file
- **`@return`** [Integer] Number of nodes soft-deleted

**`@example`**
```ruby
count = htm.unload_file('/path/to/doc.md')
puts "Unloaded #{count} chunks"
```

### `unmerge_entity(name)` <a id="method-i-unmerge_entity"></a> <a id="unmerge_entity-instance_method"></a>
Undo a merge: the entity stands for itself again, with the aliases, mentions
and profile entries it had
- **`@param`** `name` [String, Integer, HTM::Models::Entity] the merged entity's own name, id or record
- **`@raise`** [NotFoundError] when no merged entity has that name or id
- **`@raise`** [EntityError] when several do, or another entity took its name meanwhile
- **`@return`** [Hash] its summary (see #entity)

**`@example`**
```ruby
htm.unmerge_entity("A. Chen")
```
