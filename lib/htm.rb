# frozen_string_literal: true

require 'forwardable'
require_relative "htm/version"
require_relative "htm/errors"
require_relative "htm/config"
require_relative "htm/namespace"
require_relative "htm/metadata_match"
require_relative "htm/reserved_tags"
require_relative "htm/material"
require_relative "htm/event_time"
require_relative "htm/epistemics"
require_relative "htm/tag_scope"
require_relative "htm/search_filters"
require_relative "htm/circuit_breaker"
require_relative "htm/sequel_config"
require_relative "htm/creation_lock"
require_relative "htm/database"
require_relative "htm/long_term_memory"
require_relative "htm/working_memory"
require_relative "htm/embedding_service"
require_relative "htm/tag_service"
require_relative "htm/proposition_service"
require_relative "htm/proposition_context"
require_relative "htm/entity_text"
require_relative "htm/entity_service"
require_relative "htm/entity_resolver"
require_relative "htm/entity_propagation"
require_relative "htm/enrichment_stamp"
require_relative "htm/embedding_profile"
require_relative "htm/entity_agreement"
require_relative "htm/node_merge"
require_relative "htm/forgetting"
require_relative "htm/write_gate"
require_relative "htm/entity_lookup"
require_relative "htm/clock_zone"
require_relative "htm/entity_scope"
require_relative "htm/profile"
require_relative "htm/timeframe_extractor"
require_relative "htm/timeframe"
require_relative "htm/job_adapter"
require_relative "htm/jobs/generate_embedding_job"
require_relative "htm/jobs/generate_tags_job"
require_relative "htm/jobs/generate_embeddings_batch_job"
require_relative "htm/jobs/generate_tags_batch_job"
require_relative "htm/jobs/generate_propositions_job"
require_relative "htm/jobs/generate_entities_job"
require_relative "htm/jobs/generate_relationships_job"
require_relative "htm/loaders/markdown_chunker"
require_relative "htm/loaders/markdown_loader"
require_relative "htm/workflows/remember_workflow"
require_relative "htm/observability"
require_relative "htm/telemetry"
require_relative "htm/working_memory_channel"
require_relative "htm/robot_group"
require_relative "htm/robots"
require_relative "htm/input_validator"
require_relative "htm/request_options"
require_relative "htm/node_enrichment"
require_relative "htm/file_memory"
require_relative "htm/knowledge_memory"
require_relative "htm/entity_memory"
require_relative "htm/profile_memory"
require_relative "htm/facet_memory"
require_relative "htm/hygiene"
require_relative "htm/hygiene_memory"
require_relative "htm/class_methods"
require_relative "htm/startup_prompt"
require_relative "htm/tag_tree"
require_relative "htm/tag_usage"
require_relative "htm/timeline"
require_relative "htm/recall_log"
require_relative "htm/domain_import"
require_relative "htm/authority_match"
require_relative "htm/tag_vocabulary"

require "pg"
require "securerandom"
require "uri"

# Load Rails integration if Rails is defined
require_relative "htm/railtie" if defined?(Rails::Railtie)

# HTM (Hierarchical Temporal Memory) - Intelligent memory management for LLM robots
#
# HTM implements a two-tier memory system:
# - Working Memory: Token-limited, active context for immediate LLM use
# - Long-term Memory: Durable PostgreSQL storage with pgvector for permanent knowledge
#
# Key Features:
# - Never forgets unless explicitly told (soft delete by default)
# - RAG-based retrieval (temporal + semantic search via pgvector)
# - Multi-robot "hive mind" - all robots share global memory
# - Hierarchical tagging system for knowledge organization
# - Async background processing for embeddings and tags
#
# @example Basic usage
#   htm = HTM.new(robot_name: "Code Helper")
#
#   # Remember information
#   htm.remember("We decided to use PostgreSQL for HTM", metadata: { source: "architect" })
#
#   # Recall from the past
#   memories = htm.recall("PostgreSQL", timeframe: "last week")
#
#   # Create context for LLM
#   context = htm.working_memory.assemble_context(strategy: :balanced)
#
class HTM
  extend Forwardable
  include FileMemory
  include KnowledgeMemory
  include EntityMemory
  include ProfileMemory
  include FacetMemory
  include HygieneMemory

  attr_reader :robot_id, :working_memory, :long_term_memory

  # @!attribute [r] robot_name
  #   @return [String]
  # @!attribute [r] namespace
  #   @return [String] where this instance remembers and recalls
  # @!attribute [r] session
  #   @return [String, nil] the session what it remembers belongs to
  def_delegators :@settings, :robot_name, :namespace, :session

  # Validation constants
  MAX_KEY_LENGTH = 255
  MAX_VALUE_LENGTH = 1_000_000  # 1MB
  MAX_ARRAY_SIZE = 1000

  VALID_RECALL_STRATEGIES = %i[vector fulltext hybrid].freeze

  # Kinds of change remember(supersedes:) and the contradiction detector record
  TRANSITIONS = %w[removed restored changed].freeze

  # Initialize a new HTM instance
  #
  # @param working_memory_size [Integer] Maximum tokens for working memory
  # @param robot_name [String, nil] Human-readable name for this robot (auto-generated if nil)
  # @param db_config [Hash, nil] Database configuration (uses ENV['HTM_DATABASE__URL'] if nil)
  # @param db_cache_size [Integer] Number of database query results to cache (0 disables)
  # @param db_cache_ttl [Integer] Database cache TTL in seconds
  # @param namespace [String, nil] The namespace everything this instance remembers goes to
  #   and everything it reads comes from (default: the current one, normally
  #   HTM.config.namespace). See HTM::Namespace for the names allowed.
  # @param session [String, nil] The conversation or run this instance belongs to: the
  #   default for remember(session:). It limits nothing that is read.
  # @raise [ValidationError] for a namespace or session that is not a valid name
  # @raise [DomainError] when the domain of the namespace cannot be used
  #
  # The connection pool and its session settings are shared by every HTM
  # instance in the process; set them with database.pool_size,
  # database.timeout, database.statement_timeout and
  # database.hnsw_ef_search (HTM.configure or
  # HTM_DATABASE__* env vars).
  #
  def initialize(working_memory_size: 128_000, robot_name: nil, db_config: nil,
                 db_cache_size: 1000, db_cache_ttl: 300, namespace: nil, session: nil)
    @settings = HTM::Settings.new(working_memory_size:, robot_name:, db_config:, db_cache_size:, db_cache_ttl:,
                                  namespace:, session:).checked

    # Establish Sequel connection if not already connected
    HTM::SequelConfig.establish_connection! unless HTM::SequelConfig.db
    HTM::Domain.for(@settings.namespace) # a domain that cannot be used is reported here, not in a job

    @working_memory   = HTM::WorkingMemory.new(max_tokens: working_memory_size, namespace: self.namespace)
    @long_term_memory = @settings.build_long_term_memory

    # Register this robot in the database and get its integer ID
    @robot_id = @long_term_memory.register_robot(robot_name)
  end

  # Remember new information
  #
  # Stores content in long-term memory and adds it to working memory.
  # Embeddings and hierarchical tags are automatically extracted by LLM in the background.
  #
  # @param content [String] The information to remember (required, cannot be nil or empty)
  # @param tags [Array<String>] Manual tags to assign (optional, in addition to auto-extracted tags)
  # @param metadata [Hash] Arbitrary JSONB metadata
  # @param occurred_at [Time, Date, String, nil] When the remembered event happened
  #   (ISO8601 or natural language). Without it, HTM infers one from the content
  #   ("yesterday", "3 days ago", "March 3, 2025") when event_time.infer is on,
  #   else uses the recording time.
  # @param occurred_until [Time, Date, String, nil] End of the event, for a span
  # @param valid_from [Time, Date, String, nil] When the stated state became true
  #   (default: occurred_at)
  # @param valid_until [Time, Date, String, nil] When the stated state stopped being true
  # @param supersedes [Integer, Array<Integer>, nil] Active node(s) this memory replaces. Each
  #   is retired (soft-deleted, its validity closed) and linked in the timeline, in the same
  #   transaction as the new node.
  # @param reason [String, nil] Why the superseded memories are wrong now
  # @param transition [String, Symbol, nil] Kind of change: removed, restored or changed
  # @param status [String, Symbol] How the content is known: asserted (default), extracted,
  #   inferred or hypothesis. Applies to a new node only.
  # @param confidence [Float, nil] Confidence in the content, 0.0 to 1.0. Applies to a new node only.
  # @param evidence [Integer, Array<Integer>, nil] Node(s) the content rests on; each is linked
  #   derived_from (also when the content was already stored)
  # @param entities [Array<Hash>] Entities the caller knows the content mentions, each
  #   { name:, type: } (and surface_text:, when the content writes the entity another
  #   way). They are linked at once, whatever entity.enabled says, and reach
  #   the node's propositions. Extraction still runs when it is enabled: it adds the
  #   entities the caller did not list, and a repeated link changes nothing.
  # @param gate [Symbol] What the write gate examines when write_gate.mode is warn or strict:
  #   :all (default), :secrets (secrets only, as for a file chunk) or :none
  # @param session [String, nil] The session the memory belongs to (default: the one HTM.new was
  #   given; nil for none). Content that is already stored keeps the session it has.
  # @return [Integer] Database ID of the memory node
  # @raise [RejectedError] in write_gate.mode strict, when the content is noise or holds a
  #   secret; nothing is stored, sent to a provider or enqueued (see HTM::WriteGate)
  # @raise [ValidationError] If content is nil, empty, or exceeds maximum size, a
  #   superseded id is not an active node, an evidence id is unknown, the status
  #   or confidence is invalid, or entities is not a list of { name:, type: }
  # @raise [EntityError] for a blank entity name or a type that is not configured
  #
  # @example Remember with source
  #   node_id = htm.remember("PostgreSQL is great for HTM")
  #
  # @example Remember with manual tags
  #   node_id = htm.remember("Time-series data", tags: ["database:timescaledb"])
  #
  # @example Remember with metadata
  #   node_id = htm.remember("User prefers dark mode", metadata: { source: "user", confidence: 0.95 })
  #
  # @example Remember something that happened earlier
  #   htm.remember("Deployed v2 to production", occurred_at: "2026-03-03")
  #   htm.remember("Alice moved to Berlin", valid_from: "2025-06-01")
  #
  # @example Replace an outdated memory, keeping it in the timeline
  #   htm.remember("The API rate limit is 500 req/min", supersedes: 42,
  #                reason: "limit lowered", transition: :changed)
  #
  # @example Record a conclusion and what it rests on
  #   htm.remember("Alice probably moved to Berlin", status: :inferred, confidence: 0.6, evidence: [12, 15])
  #
  # @example Name the entities the content is about
  #   htm.remember("Kickoff with Globex", entities: [{ name: "Globex", type: :organization }])
  #
  # @yieldparam node_id [Integer] the stored node, before the jobs that enrich it are queued
  #
  def remember(content, tags: [], metadata: {}, occurred_at: nil, occurred_until: nil, valid_from: nil, valid_until: nil,
               supersedes: nil, reason: nil, transition: nil, status: :asserted, confidence: nil, evidence: nil, entities: [],
               gate: :all, session: self.session)
    content = InputValidator.remember_content!(content)
    InputValidator.tags!(tags)
    InputValidator.metadata!(metadata)
    times = InputValidator.event_times!(occurred_at:, occurred_until:, valid_from:, valid_until:)
    metadata = HTM::WriteGate.stamped(metadata, HTM::WriteGate.screen(content, scope: gate))
    known = known_entities(entities)
    result = store_node(content, session: InputValidator.session!(session), metadata:,
                                 event_time: HTM::EventTime.for_content(content, **times),
                                 knowledge: knowledge(status, confidence, evidence),
                                 change: supersede_change(supersedes, reason:, transition:))
    yield result[:node_id] if block_given?
    enrich_knowing(result, known, tags:, token_count: result[:token_count])
    remembered(content, result)
  end

  # Recall memories from a timeframe and topic
  #
  # @param topic [String, nil] Topic to search for. Without one (nil or blank) the filters
  #   alone decide: the memories that pass them, newest first on the time_axis, whatever the
  #   strategy, with no embedding and no model call. At least one filter is then required.
  # @param timeframe [nil, Range, Array<Range>, Date, DateTime, Time, String, Symbol] Time filter
  #   - nil: No time filter (search all memories)
  #   - Range: Time range (e.g., 7.days.ago..Time.now)
  #   - Array<Range>: Multiple time windows (OR'd together)
  #   - Date: Entire day
  #   - DateTime/Time: Entire day containing that moment
  #   - String: Natural language (e.g., "last week", "few days ago")
  #   - :auto: Extract timeframe from topic query automatically
  # @param limit [Integer] Maximum number of nodes to retrieve (default: 20)
  # @param strategy [Symbol] Search strategy (:vector, :fulltext, :hybrid) (default: :fulltext)
  # @param with_relevance [Boolean] Include dynamic relevance scores (default: false)
  # @param query_tags [Array<String>] Tags to boost relevance (default: [])
  # @param raw [Boolean] Return full node hashes (true) or just content strings (false) (default: false)
  # @param metadata [Hash] Only memories with these metadata values (default: {}). Every key
  #   must match; an Array means one of its values, and a stored list matches when it holds the value.
  #   HTM::MetadataMatch.of(other_key: value) among the values joins another key by "or".
  # @param time_axis [Symbol] Which time the timeframe reads: :event (default; when the
  #   memory happened, matching any overlap with its span) or :recorded (when HTM stored it)
  # @param as_of [Time, Date, String, nil] Only memories whose state was true at that moment
  #   (valid_from/occurred_at at or before it, valid_until after it or unset)
  # @param include_history [Boolean] Follow each match with the earlier states it replaced
  # @param status [String, Symbol, Array, nil] Only memories with these epistemic statuses
  #   (e.g. [:asserted, :extracted] for direct evidence only)
  # @param min_confidence [Float, nil] Only memories at least this confident (unrated counts as 1.0)
  # @param entity [String, Integer, HTM::Models::Entity, nil] Only memories that mention this
  #   entity: its name, an alias, its id or the record. Everything merged into it counts;
  #   a name memory does not know matches nothing.
  # @param entities [Array, nil] Only memories that mention these entities (with entity, if given)
  # @param entity_match [Symbol] :any (default) of the entities, or :all of them
  # @param entity_type [String, Symbol, Array, nil] Only memories that mention an entity of the
  #   type(s); also the types an entity name is looked up in
  # @param explain [Boolean] Add 'explain' to each result: its rank and raw score in each search
  #   that found it, its RRF score (hybrid) and any later adjustment. Returns full node hashes,
  #   as raw: true does. See HTM::LongTermMemory::SearchExplanation for the hash.
  # @param rerank [Boolean, nil] Hybrid only: false returns the fused order as it is, true reranks
  #   the fused candidates; nil (default) does what rerank.enabled says (see HTM::LongTermMemory::Reranker)
  # @param now [Time, Date, String, nil] The moment the question is asked (default: the current time).
  #   Relative time phrases ("last week", timeframe: :auto) and, with with_relevance, a memory's age
  #   are measured from it, in its zone. Without an explicit timeframe, memories from after it (on the
  #   time_axis) are left out. It is independent of as_of, which asks what was true at a moment and
  #   does not move the clock.
  # @param namespace [String, Array<String>, :all, nil] Read this namespace instead of the instance's
  #   own, or several, or every one (nil: its own). Raw results then name each memory's 'namespace'.
  #   What is found joins working memory; nothing is written to another namespace but the count of
  #   the access.
  # @param session [String, Array<String>, nil] Only memories remembered in this session (or these)
  # @param node_ids [Array<Integer>, Integer, nil] Only these memories, such as those of documents chosen
  #   before (at most 1,000,000). nil filters nothing, an empty list matches nothing, and an id that is unknown,
  #   forgotten or in a namespace that is not read matches nothing. The earlier states that
  #   include_history adds need not be among them. The recall log keeps how many there were, not which.
  # @param tags [Array<String>] Only memories under these tags: that carry the tag or one below it
  # @param tag_match [Symbol] :any (default) of the tags, or :all of them
  # @param sources [Array<Symbol>, nil] Hybrid only: the searches fused for this call, of :fulltext, :tags,
  #   :vector, :entities and :relationships (nil: all but search.disabled_sources). Without :tags no
  #   model is asked about the topic; without :vector it is not embedded either.
  # @param offset [Integer] Results to skip, for the next page of a list: offset: 40, limit: 20 is the third.
  #   Not with with_relevance, whose scores depend on the candidates compared.
  # @param distinct [String, Symbol, nil] A top-level metadata key that tells documents apart which are
  #   stored as several memories (e.g. "document_id"). Each result is then the best matching memory of
  #   another document, so limit and offset count documents, as #count(distinct:) does. Memories without
  #   the key are left out, and so are propositions, which do not take over their source's metadata.
  #   When several namespaces are read, the key has to be unique across them. Not with include_history.
  # @param observe [Boolean] false only looks: working memory, access counts, this robot's activity and
  #   the recall log stay as they are
  # @param embedding_service [#embed_query, nil] Embeds the topic in place of HTM, for :vector and :hybrid:
  #   embed_query(topic) gives its vector, made with the configured embedding model and its query prefix.
  #   One that remembers the vectors it gave spares the model a topic that was asked before. Results are
  #   cached by the topic and the configured model, whatever service embedded it.
  # @return [Array<String>, Array<Hash>] Content strings (raw: false) or full node hashes (raw: true);
  #   raw hashes include 'epistemic_status', 'confidence', 'evidence' and 'conflicts'
  # @raise [ValidationError] for an invalid option value, or a nil topic without a filter
  #
  # While recall_log.enabled is set (it is off by default), each recall is also written to the
  # recall log: the query, its options, this robot and the returned node ids with their scores,
  # never their content. Read it with HTM::RecallLog.recent and HTM::RecallLog.for_node.
  #
  # @example Basic usage - no time filter (returns content strings)
  #   memories = htm.recall("PostgreSQL")
  #   # => ["PostgreSQL is great for time-series data", "PostgreSQL with TimescaleDB..."]
  #
  # @example With explicit timeframe
  #   memories = htm.recall("PostgreSQL", timeframe: "last week")
  #   memories = htm.recall("PostgreSQL", timeframe: Date.today)
  #   memories = htm.recall("PostgreSQL", timeframe: 7.days.ago..Time.now)
  #
  # @example Auto-extract timeframe from query
  #   memories = htm.recall("what did we discuss last week about PostgreSQL", timeframe: :auto)
  #   # Extracts "last week" as timeframe, searches for "what did we discuss about PostgreSQL"
  #
  # @example As if asked at another moment
  #   htm.recall("what changed in the deploy pipeline last week", timeframe: :auto, now: Time.utc(2026, 2, 18))
  #   # Searches 2026-02-08 to 2026-02-14 (UTC), whatever today is
  #
  # @example Multiple time windows
  #   memories = htm.recall("meetings", timeframe: [last_monday, last_friday])
  #
  # @example What was true at a moment
  #   htm.recall("Alice lives in", as_of: "2025-01-01")
  #
  # @example When HTM recorded it, not when it happened
  #   htm.recall("deploys", timeframe: "last week", time_axis: :recorded)
  #
  # @example Filter by metadata
  #   memories = htm.recall("preferences", metadata: { source: "user" })
  #   memories = htm.recall("decisions", metadata: { type: "architectural" })
  #
  # @example Direct evidence only
  #   htm.recall("Alice", status: %i[asserted extracted], min_confidence: 0.8)
  #
  # @example Only memories about an entity
  #   htm.recall("travel plans", entity: "Alice Chen")
  #   htm.recall("contracts", entities: ["Globex", "Acme Corp"], entity_match: :all)
  #   htm.recall("outages", entity_type: :service, timeframe: "last month")
  #
  # @example Also what every customer may know
  #   htm.recall("refund policy", namespace: ["customer-42", "shared"])
  #
  # @example Only this conversation
  #   htm.recall("the address", session: conversation.id)
  #
  # @example Only memories chosen before, so that limit counts among them
  #   htm.recall("amyloid", strategy: :hybrid, node_ids: [12, 15, 40], limit: 10)
  #
  # @example Narrowed by tags and metadata, with and without words
  #   htm.recall("amyloid", tags: ["mesh:diseases"], metadata: { journal: ["Cell Rep", "Pediatrics"], kind: "review" })
  #   htm.recall(nil, tags: ["mesh:chemicals"], timeframe: "2024-01-01..2024-12-31", limit: 25)
  #
  # @example Documents stored in pieces, each shown with its best passage
  #   htm.recall("amyloid", distinct: "document_id", limit: 25, offset: 25, raw: true)
  #
  # @example Hybrid without the model that reads the question
  #   htm.recall("amyloid", strategy: :hybrid, sources: %i[fulltext vector entities], observe: false)
  #
  # @example Why each memory was returned
  #   htm.recall("pgvector index limits", strategy: :hybrid, explain: true).first['explain']
  #   # => { 'strategy' => 'hybrid', 'rrf_score' => 0.0325, 'adjustments' => [],
  #   #      'searches' => { 'fulltext' => { 'rank' => 2, 'score' => 1.06, 'score_name' => 'text_rank', 'rrf_term' => 0.0161 },
  #   #                      'vector'   => { 'rank' => 1, 'score' => 0.83, 'score_name' => 'similarity', 'rrf_term' => 0.0164 } } }
  #
  def recall(topic, timeframe: nil, limit: 20, strategy: :fulltext, with_relevance: false,
             query_tags: [], raw: false, metadata: {}, time_axis: :event, as_of: nil, include_history: false,
             status: nil, min_confidence: nil, entity: nil, entities: nil, entity_match: :any, entity_type: nil,
             explain: false, rerank: nil, now: nil, namespace: nil, session: nil, tags: [], tag_match: :any,
             sources: nil, observe: true, offset: 0, distinct: nil, embedding_service: nil, node_ids: nil)
    query = HTM::RecallQuery.build(topic, timeframe:, limit:, strategy:, with_relevance:,
                                          query_tags:, raw:, metadata:, time_axis:, as_of:, include_history:,
                                          status:, min_confidence:, entity:, entities:, entity_match:, entity_type:,
                                          explain:, rerank:, now:, namespace:, session:, tags:, tag_match:, sources:, observe:, offset:,
                                          distinct:, embedding_service:, node_ids:)
    query.present(recalled(query))
  end

  # Forget a memory node (soft delete by default, permanent delete requires confirmation)
  #
  # By default, performs a soft delete (sets deleted_at timestamp). The node
  # remains in the database but is excluded from queries. Use soft: false
  # with confirm: :confirmed for permanent deletion.
  #
  # The propositions extracted from the memory are forgotten with it, and
  # #restore brings them back. One stays when another active memory yields it
  # too, or when it was also remembered directly. A digest or a rewritten
  # memory that restates the fact is a memory of its own and stays.
  #
  # @param node_id [Integer] ID of the node to delete
  # @param soft [Boolean] If true (default), soft delete; if false, permanent delete
  # @param confirm [Symbol] Must be :confirmed to proceed with permanent deletion
  # @return [Boolean] true if deleted
  # @raise [HTM::ValidationError] if node_id is not a positive Integer
  # @raise [ArgumentError] if permanent deletion requested without confirmation
  # @raise [HTM::NotFoundError] if node doesn't exist
  #
  # @example Soft delete (recoverable)
  #   htm.forget(node_id)
  #   htm.forget(node_id, soft: true)
  #
  # @example Permanent delete (requires confirmation)
  #   htm.forget(node_id, soft: false, confirm: :confirmed)
  #
  def forget(node_id, soft: true, confirm: nil)
    InputValidator.positive_integer!(node_id, "node_id")
    deletion = HTM::Deletion.build(soft:, confirm:)

    find_node!(node_id)
    discard([node_id], deletion)
    true
  end

  # Forget all nodes whose content includes the given string
  #
  # Performs a soft delete on all matching nodes. The nodes remain in the
  # database but are excluded from queries. Use case-insensitive LIKE matching.
  #
  # @param content_substring [String] Substring to search for in node content
  # @param soft [Boolean] If true (default), soft delete; if false, permanent delete
  # @param confirm [Symbol] Must be :confirmed to proceed with permanent deletion
  # @return [Array<Integer>] IDs of the matching nodes, all deleted. The
  #   propositions forgotten with them (see #forget) are not listed unless
  #   they match too; restoring their source brings those back.
  # @raise [ArgumentError] if content_substring is blank
  # @raise [ArgumentError] if permanent deletion requested without confirmation
  #
  # @example Soft delete all nodes containing "deprecated"
  #   htm.forget_content("deprecated")
  #   # => [42, 56, 78]  # IDs of deleted nodes
  #
  # @example Permanent delete all nodes containing "test data"
  #   htm.forget_content("test data", soft: false, confirm: :confirmed)
  #
  def forget_content(content_substring, soft: true, confirm: nil)
    raise ArgumentError, "Content substring cannot be blank" if content_substring.to_s.strip.empty?

    deletion = HTM::Deletion.build(soft:, confirm:)

    # Find all nodes containing the substring (case-insensitive)
    pattern  = "%#{HTM::SqlBuilder.sanitize_like_pattern(content_substring)}%"
    node_ids = HTM::Models::Node.where(Sequel.ilike(:content, pattern)).select_map(:id)

    if node_ids.empty?
      HTM.logger.info "No nodes found containing: #{content_substring}"
      return []
    end

    forgotten = discard(node_ids, deletion).named

    HTM.logger.info "Forgot #{forgotten.length} nodes containing: #{content_substring}"
    forgotten
  end

  # Restore a soft-deleted memory node, and the propositions that were
  # forgotten with it (not any that was forgotten at another time)
  #
  # @param node_id [Integer] ID of the soft-deleted node to restore
  # @return [Boolean] true if restored
  # @raise [HTM::ValidationError] if node_id is not a positive Integer
  # @raise [HTM::NotFoundError] if the node doesn't exist
  # @raise [HTM::ValidationError] if the node isn't soft-deleted
  #
  # @example
  #   htm.forget(node_id)        # Soft delete
  #   htm.restore(node_id)       # Bring it back
  #
  def restore(node_id)
    InputValidator.positive_integer!(node_id, "node_id")

    node = find_node!(node_id)
    raise HTM::ValidationError, "Node #{node_id} is not soft-deleted" unless node.deleted?

    node.restore!
    @long_term_memory.clear_cache!  # Invalidate cache since node is visible again
    HTM.logger.info "Node #{node_id} restored"

    update_robot_activity
    true
  end

  # Permanently delete all soft-deleted nodes of this namespace older than specified time
  #
  # @param older_than [Time, ActiveSupport::Duration] Purge nodes soft-deleted before this time
  # @param confirm [Symbol] Must be :confirmed to proceed
  # @return [Integer] Number of nodes permanently deleted
  # @raise [ArgumentError] if confirmation not provided
  #
  # @example Purge nodes deleted more than 30 days ago
  #   htm.purge_deleted(older_than: 30.days.ago, confirm: :confirmed)
  #
  # @example Purge nodes deleted before a specific date
  #   htm.purge_deleted(older_than: Time.new(2024, 1, 1), confirm: :confirmed)
  #
  def purge_deleted(older_than:, confirm: nil)
    HTM::Confirmation.new(confirm).require!("Purge requires confirm: :confirmed")

    count = HTM::Models::Node.purge_deleted(older_than: older_than)
    @long_term_memory.clear_cache!  # Like every permanent delete, invalidate cached results
    HTM.logger.info "Purged #{count} soft-deleted nodes older than #{older_than}"

    count
  end

  # Clear all nodes from working memory
  #
  # Marks all nodes as evicted from working memory (in database) and clears
  # the in-memory cache. Nodes remain in long-term memory.
  #
  # @return [Integer] Number of nodes cleared from working memory
  #
  # @example
  #   htm.clear_working_memory  # => 5
  #
  def clear_working_memory
    # Clear in-memory cache
    @working_memory.clear

    # Update database: mark all as evicted from working memory
    count = HTM::Models::RobotNode
            .where(robot_id: @robot_id, working_memory: true)
            .update(working_memory: false)

    HTM.logger.info "Cleared #{count} nodes from working memory"
    count
  end

  private

  def update_robot_activity
    @long_term_memory.update_robot_activity(@robot_id)
  end

  # Logs the outcome of LongTermMemory#add and starts enrichment: background
  # jobs for a new node, manual tags only for one that already existed
  def enrich(result, tags:, token_count:)
    node_id    = result[:node_id]
    enrichment = HTM::NodeEnrichment.new(node_id, robot_id: @robot_id)

    if result[:is_new]
      HTM.logger.info "Node #{node_id} created for robot #{robot_name} (#{token_count} tokens)"
      enrichment.enrich_new(tags:)
    else
      remember_count = result[:robot_node].remember_count
      HTM.logger.info "Node #{node_id} already exists, linked to robot #{robot_name} (remember_count: #{remember_count})"
      enrichment.add_manual_tags(tags)
    end
  end

  # Puts a node #remember just stored into working memory and marks the
  # robot active
  #
  # @param content [String]
  # @param result [Hash] what #store_node returned
  # @return [Integer] the node id
  def remembered(content, result)
    node_id, token_count = result.values_at(:node_id, :token_count)
    make_room_for(token_count)
    @working_memory.add(node_id, content, token_count: token_count, access_count: 0)
    result[:robot_node].update(working_memory: true)
    update_robot_activity
    node_id
  end

  # Adds a node row returned by a recall search to working memory
  def add_to_working_memory(row)
    entry = HTM::WorkingMemory::Entry.recalled(row)
    make_room_for(entry.token_count)
    @working_memory.add_entry(row['id'], entry)
  end

  # Evicts from working memory until token_count fits, marking the evicted
  # nodes in the database
  def make_room_for(token_count)
    return if @working_memory.has_space?(token_count)

    evicted_keys = @working_memory.evict_to_make_space(token_count).map { it[:key] }
    @long_term_memory.mark_evicted(robot_id: @robot_id, node_ids: evicted_keys) if evicted_keys.any?
  end

  # Finds a node, including soft-deleted ones
  def find_node!(node_id)
    HTM::Models::Node.with_deleted.first(id: node_id) or raise HTM::NotFoundError, "Node not found: #{node_id}"
  end

  # Soft or permanently deletes nodes, and the propositions that go with
  # them, as the deletion says; takes them out of working memory and marks
  # the robot active
  #
  # @param node_ids [Array<Integer>]
  # @param deletion [Deletion]
  # @return [HTM::Forgetting::Forgotten]
  def discard(node_ids, deletion)
    operation, how = deletion.permanent? ? %i[forget_permanently permanently] : %i[forget soft]
    forgotten = @long_term_memory.public_send(operation, node_ids)
    @working_memory.remove_all(node_ids | forgotten.all)
    HTM.logger.info "Nodes #{node_ids.join(', ')} #{how} deleted, with #{forgotten.propositions.size} propositions"
    update_robot_activity
    forgotten
  end

  # Every public method works in the instance's namespace, the ones of the included modules too
  HTM::Namespace::Bound.wrap(self, public_instance_methods - Object.public_instance_methods -
                                    %i[robot_id robot_name working_memory long_term_memory namespace session])
end
