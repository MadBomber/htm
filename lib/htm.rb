# frozen_string_literal: true

require_relative "htm/version"
require_relative "htm/errors"
require_relative "htm/config"
require_relative "htm/event_time"
require_relative "htm/epistemics"
require_relative "htm/search_filters"
require_relative "htm/circuit_breaker"
require_relative "htm/sequel_config"
require_relative "htm/database"
require_relative "htm/long_term_memory"
require_relative "htm/working_memory"
require_relative "htm/embedding_service"
require_relative "htm/tag_service"
require_relative "htm/proposition_service"
require_relative "htm/timeframe_extractor"
require_relative "htm/timeframe"
require_relative "htm/job_adapter"
require_relative "htm/jobs/generate_embedding_job"
require_relative "htm/jobs/generate_tags_job"
require_relative "htm/jobs/generate_propositions_job"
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
require_relative "htm/class_methods"
require_relative "htm/startup_prompt"
require_relative "htm/tag_tree"
require_relative "htm/timeline"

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
  include FileMemory

  attr_reader :robot_id, :robot_name, :working_memory, :long_term_memory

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
  #
  # The connection pool and its session settings are shared by every HTM
  # instance in the process; set them with database.pool_size,
  # database.timeout and database.statement_timeout (HTM.configure or
  # HTM_DATABASE__* env vars).
  #
  def initialize(working_memory_size: 128_000, robot_name: nil, db_config: nil,
                 db_cache_size: 1000, db_cache_ttl: 300)
    settings = HTM::Settings.new(working_memory_size:, robot_name:, db_config:, db_cache_size:, db_cache_ttl:)

    # Establish Sequel connection if not already connected
    HTM::SequelConfig.establish_connection! unless HTM::SequelConfig.db

    @robot_name       = settings.robot_name_or_generated
    @working_memory   = HTM::WorkingMemory.new(max_tokens: settings.working_memory_size)
    @long_term_memory = settings.build_long_term_memory

    # Register this robot in the database and get its integer ID
    @robot_id = @long_term_memory.register_robot(@robot_name)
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
  # @return [Integer] Database ID of the memory node
  # @raise [ValidationError] If content is nil, empty, or exceeds maximum size, a
  #   superseded id is not an active node, an evidence id is unknown, or the status
  #   or confidence is invalid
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
  def remember(content, tags: [], metadata: {}, occurred_at: nil, occurred_until: nil, valid_from: nil, valid_until: nil,
               supersedes: nil, reason: nil, transition: nil, status: :asserted, confidence: nil, evidence: nil)
    content = InputValidator.remember_content!(content)
    InputValidator.tags!(tags)
    InputValidator.metadata!(metadata)
    event_time = HTM::EventTime.for_content(
      content, **InputValidator.event_times!(occurred_at:, occurred_until:, valid_from:, valid_until:)
    )
    change = supersede_change(supersedes, reason:, transition:)
    knowledge = knowledge(status, confidence, evidence)

    token_count = HTM.count_tokens(content)
    result = HTM.db.transaction do
      @long_term_memory.add(
        content: content, token_count: token_count, robot_id: @robot_id,
        embedding: nil, metadata: metadata, event_time:,
        epistemic_status: knowledge[:status], confidence: knowledge[:confidence]
      ).tap do |row|
        supersede_all(row[:node_id], change)
        HTM::Epistemics.record_evidence(row[:node_id], knowledge[:evidence], process: :caller, robot_id: @robot_id)
      end
    end
    enrich(result, tags:, status: knowledge[:status], token_count:)

    node_id = result[:node_id]
    store_in_working_memory(node_id, content, token_count: token_count, robot_node: result[:robot_node])
    update_robot_activity
    node_id
  end

  # Recall memories from a timeframe and topic
  #
  # @param topic [String] Topic to search for (required)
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
  # @param metadata [Hash] Filter by metadata fields using JSONB containment (default: {})
  # @param time_axis [Symbol] Which time the timeframe reads: :event (default; when the
  #   memory happened, matching any overlap with its span) or :recorded (when HTM stored it)
  # @param as_of [Time, Date, String, nil] Only memories whose state was true at that moment
  #   (valid_from/occurred_at at or before it, valid_until after it or unset)
  # @param include_history [Boolean] Follow each match with the earlier states it replaced
  # @param status [String, Symbol, Array, nil] Only memories with these epistemic statuses
  #   (e.g. [:asserted, :extracted] for direct evidence only)
  # @param min_confidence [Float, nil] Only memories at least this confident (unrated counts as 1.0)
  # @return [Array<String>, Array<Hash>] Content strings (raw: false) or full node hashes (raw: true);
  #   raw hashes include 'epistemic_status', 'confidence', 'evidence' and 'conflicts'
  # @raise [ValidationError] for an invalid option value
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
  def recall(topic, timeframe: nil, limit: 20, strategy: :fulltext, with_relevance: false,
             query_tags: [], raw: false, metadata: {}, time_axis: :event, as_of: nil, include_history: false,
             status: nil, min_confidence: nil)
    query = HTM::RecallQuery.build(topic, timeframe:, limit:, strategy:, with_relevance:,
                                          query_tags:, raw:, metadata:, time_axis:, as_of:, include_history:,
                                          status:, min_confidence:)
    nodes = query.search(@long_term_memory)

    # Add to working memory (evict if needed); earlier states never go there
    nodes.each { add_to_working_memory(it) }

    update_robot_activity
    query.present(query.annotate(query.with_history(nodes)))
  end

  # Confirm a memory: upgrade it to asserted on the strength of other
  # memories. Each evidence node gets a confirms link to it that keeps the
  # status it had before.
  #
  # @param node_id [Integer] the active node to confirm
  # @param evidence [Integer, Array<Integer>] nodes that confirm it (at least one)
  # @param reason [String, nil] why the evidence settles it
  # @param confidence [Float, nil] the node's new confidence (unchanged when nil)
  # @return [Hash] { node_id:, epistemic_status:, prior_status:, confidence:, evidence: }
  # @raise [ValidationError] without evidence, or for unknown evidence or a bad confidence
  # @raise [NotFoundError] when the node is not active
  #
  # @example
  #   htm.confirm(88, evidence: 91, reason: "Alice said so herself")
  #
  def confirm(node_id, evidence:, reason: nil, confidence: nil)
    result = HTM::Epistemics.confirm(node_id, evidence:, reason:, confidence: HTM::Epistemics.confidence!(confidence),
                                              robot_id: @robot_id)
    @long_term_memory.clear_cache!
    update_robot_activity
    result
  end

  # When was something first mentioned, and can memory establish it?
  #
  # Searches for +topic+ and judges the matches: direct evidence is asserted
  # or extracted with a known event time, everything else is indirect. The
  # first mention is established only when no indirect evidence points
  # earlier than the earliest direct match.
  #
  # @param topic [String] what to look for
  # @param strategy [Symbol] search strategy (:fulltext, :vector, :hybrid)
  # @param limit [Integer] matches to judge at most
  # @param timeframe [Object, nil] optional time filter (as for recall)
  # @return [Hash] { topic:, established:, earliest_direct:, earlier_indirect:, earliest_known:, matches: }
  #   (see HTM::Epistemics.first_mention)
  # @raise [ValidationError] for an empty topic or an invalid option
  #
  # @example
  #   answer = htm.first_mention("Alice moved to Berlin")
  #   answer[:established] ? answer[:earliest_direct][:at] : answer[:earlier_indirect]
  #
  def first_mention(topic, strategy: :fulltext, limit: 50, timeframe: nil)
    text = topic.to_s.strip
    raise ValidationError, "first_mention topic cannot be empty" if text.empty?

    ids = HTM::RecallQuery.build(text, strategy:, limit:, timeframe:, raw: true)
                          .search(@long_term_memory).map { it['id'].to_i }
    update_robot_activity
    { topic: text, **HTM::Epistemics.first_mention(HTM::Models::Node.where(Sequel[:nodes][:id] => ids).all) }
  end

  # The history of a memory: the states it went through and the changes
  # (supersede, merge, archive) between them, oldest first
  #
  # @param subject [Integer, String] a node id (any node in the history,
  #   retired or not) or a query whose top matches seed the histories
  # @param strategy [Symbol] search strategy for a query (:fulltext, :vector, :hybrid)
  # @param limit [Integer] matches to seed from for a query
  # @param max_depth [Integer] links to follow at most from each seed
  # @return [Array<Hash>] one { node_ids:, entries: } per distinct history;
  #   entries are the states and transitions described in HTM::Timeline
  # @raise [ValidationError] for an empty subject or an invalid option
  # @raise [NotFoundError] for an unknown node id
  #
  # @example
  #   htm.timeline("where does Alice live").first[:entries].each do |entry|
  #     puts entry[:type] == 'state' ? entry[:content] : "-- #{entry[:transition]}: #{entry[:reason]}"
  #   end
  #
  def timeline(subject, strategy: :fulltext, limit: 5, max_depth: HTM::Timeline::MAX_DEPTH)
    InputValidator.positive_integer!(max_depth, "max_depth")
    seeds = timeline_seeds(subject, strategy:, limit:)
    update_robot_activity
    HTM::Timeline.histories(seeds, max_depth:)
  end

  # Forget a memory node (soft delete by default, permanent delete requires confirmation)
  #
  # By default, performs a soft delete (sets deleted_at timestamp). The node
  # remains in the database but is excluded from queries. Use soft: false
  # with confirm: :confirmed for permanent deletion.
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

    discard(find_node!(node_id), deletion)

    # Remove from working memory either way
    @working_memory.remove(node_id)

    update_robot_activity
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
  # @return [Array<Integer>] Array of node IDs that were deleted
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

    node_ids.each { forget(it, **deletion.to_h) }

    HTM.logger.info "Forgot #{node_ids.length} nodes containing: #{content_substring}"
    node_ids
  end

  # Restore a soft-deleted memory node
  #
  # @param node_id [Integer] ID of the soft-deleted node to restore
  # @return [Boolean] true if restored
  # @raise [HTM::ValidationError] if node_id is not a positive Integer
  # @raise [HTM::NotFoundError] if node doesn't exist or isn't deleted
  #
  # @example
  #   htm.forget(node_id)        # Soft delete
  #   htm.restore(node_id)       # Bring it back
  #
  def restore(node_id)
    InputValidator.positive_integer!(node_id, "node_id")

    node = find_node!(node_id)
    raise ArgumentError, "Node #{node_id} is not soft-deleted" unless node.deleted?

    node.restore!
    @long_term_memory.clear_cache!  # Invalidate cache since node is visible again
    HTM.logger.info "Node #{node_id} restored"

    update_robot_activity
    true
  end

  # Permanently delete all soft-deleted nodes older than specified time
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
  def enrich(result, tags:, status:, token_count:)
    node_id    = result[:node_id]
    enrichment = HTM::NodeEnrichment.new(node_id, robot_id: @robot_id)

    if result[:is_new]
      HTM.logger.info "Node #{node_id} created for robot #{@robot_name} (#{token_count} tokens)"
      enrichment.enrich_new(tags:, status:)
    else
      remember_count = result[:robot_node].remember_count
      HTM.logger.info "Node #{node_id} already exists, linked to robot #{@robot_name} (remember_count: #{remember_count})"
      enrichment.add_manual_tags(tags)
    end
  end

  # How remember's content is known
  #
  # @return [Hash] { status:, confidence:, evidence: }
  # @raise [ValidationError] for an unknown status or evidence id, or a bad confidence
  def knowledge(status, confidence, evidence)
    ids = InputValidator.node_ids!(evidence, "evidence")
    missing = ids - HTM::Models::Node.with_deleted.where(Sequel[:nodes][:id] => ids).select_map(Sequel[:nodes][:id])
    raise ValidationError, "evidence: no node #{missing.join(', ')}" if missing.any?

    { status: HTM::Epistemics.status!(status), confidence: HTM::Epistemics.confidence!(confidence), evidence: ids }
  end

  # What remember(supersedes:) retires and why
  #
  # @return [Hash] { ids:, reason:, transition: }
  # @raise [ValidationError] for an invalid or inactive id, or an unknown transition
  def supersede_change(supersedes, reason:, transition:)
    ids = InputValidator.node_ids!(supersedes, "supersedes")
    missing = ids - HTM::Models::Node.where(Sequel[:nodes][:id] => ids).select_map(Sequel[:nodes][:id])
    raise ValidationError, "supersedes: no active node #{missing.join(', ')}" if missing.any?

    { ids:, reason: reason&.to_s, transition: InputValidator.transition!(transition) }
  end

  # Retires each of change[:ids] in favor of node +node_id+
  def supersede_all(node_id, change)
    ids = change[:ids]
    return if ids.empty?
    raise ValidationError, "a memory cannot supersede itself (node #{node_id})" if ids.include?(node_id)

    ids.each do |stale_id|
      HTM::Robots::Actions.supersede_node(stale_id:, current_id: node_id, reason: change[:reason],
                                          transition: change[:transition], robot_id: @robot_id)
      @working_memory.remove(stale_id)
    end
    @long_term_memory.clear_cache!
  end

  # Node ids a timeline starts from: the node a numeric subject names, or
  # the top matches of a query
  def timeline_seeds(subject, strategy:, limit:)
    text = subject.to_s.strip
    raise ValidationError, "Timeline subject cannot be empty" if text.empty?
    return [find_node!(text.to_i).id] if subject.is_a?(Integer) || text.match?(/\A\d+\z/)

    HTM::RecallQuery.build(text, limit:, strategy:, raw: true).search(@long_term_memory).map { it['id'].to_i }
  end

  def store_in_working_memory(node_id, content, token_count:, robot_node:)
    make_room_for(token_count)
    @working_memory.add(node_id, content, token_count: token_count, access_count: 0)
    robot_node.update(working_memory: true)
  end

  # Adds a node row returned by a recall search to working memory
  def add_to_working_memory(row)
    node_id = row['id']
    entry   = HTM::WorkingMemory::Entry.recalled(row)

    make_room_for(entry.token_count)
    @working_memory.add_entry(node_id, entry)

    # Mark node as in working memory in the robot_nodes join table
    HTM::Models::RobotNode.first(robot_id: @robot_id, node_id: node_id)&.update(working_memory: true)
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

  # Soft or permanently deletes a node as the deletion says
  def discard(node, deletion)
    node_id = node.id
    if deletion.permanent?
      # Permanent delete (also invalidates cache internally)
      @long_term_memory.delete(node_id)
      HTM.logger.info "Node #{node_id} permanently deleted"
    else
      # Soft delete - mark as deleted but keep in database
      node.soft_delete!
      @long_term_memory.clear_cache!  # Invalidate cache since node is no longer visible
      HTM.logger.info "Node #{node_id} soft deleted"
    end
  end
end
