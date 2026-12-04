# frozen_string_literal: true

require_relative "htm/version"
require_relative "htm/loki"
require_relative "htm/errors"
require_relative "htm/config"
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
  attr_reader :robot_id, :robot_name, :working_memory, :long_term_memory

  # Validation constants
  MAX_KEY_LENGTH = 255
  MAX_VALUE_LENGTH = 1_000_000  # 1MB
  MAX_ARRAY_SIZE = 1000

  VALID_RECALL_STRATEGIES = %i[vector fulltext hybrid].freeze

  # Initialize a new HTM instance
  #
  # @param working_memory_size [Integer] Maximum tokens for working memory (default: 128,000)
  # @param robot_name [String] Human-readable name for this robot (auto-generated if not provided)
  # @param db_config [Hash] Database configuration (uses ENV['HTM_DATABASE__URL'] if not provided)
  # @param db_pool_size [Integer] Database connection pool size (default: 5)
  # @param db_query_timeout [Integer] Database query timeout in milliseconds (default: 30000)
  # @param db_cache_size [Integer] Number of database query results to cache (default: 1000, use 0 to disable)
  # @param db_cache_ttl [Integer] Database cache TTL in seconds (default: 300)
  #
  def initialize(
    working_memory_size: 128_000,
    robot_name: nil,
    db_config: nil,
    db_pool_size: 5,
    db_query_timeout: 30_000,
    db_cache_size: 1000,
    db_cache_ttl: 300
  )
    # Establish Sequel connection if not already connected
    HTM::SequelConfig.establish_connection! unless HTM::SequelConfig.db

    @robot_name = robot_name || "robot_#{SecureRandom.uuid[0..7]}"

    # Initialize components
    @working_memory = HTM::WorkingMemory.new(max_tokens: working_memory_size)
    @long_term_memory = HTM::LongTermMemory.new(
      db_config || HTM::Database.default_config,
      pool_size: db_pool_size,
      query_timeout: db_query_timeout,
      cache_size: db_cache_size,
      cache_ttl: db_cache_ttl
    )

    # Register this robot in the database and get its integer ID
    @robot_id = register_robot
  end

  # Remember new information
  #
  # Stores content in long-term memory and adds it to working memory.
  # Embeddings and hierarchical tags are automatically extracted by LLM in the background.
  #
  # @param content [String] The information to remember (required, cannot be nil or empty)
  # @param tags [Array<String>] Manual tags to assign (optional, in addition to auto-extracted tags)
  # @return [Integer] Database ID of the memory node
  # @raise [ValidationError] If content is nil, empty, or exceeds maximum size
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
  def remember(content, tags: [], metadata: {})
    raise ValidationError, "Content cannot be nil" if content.nil?
    content = content.to_s.strip
    raise ValidationError, "Content cannot be empty" if content.empty?
    validate_remember_content!(content)
    validate_remember_tags!(tags)
    validate_metadata!(metadata)

    token_count = HTM.count_tokens(content)
    result = @long_term_memory.add(
      content: content, token_count: token_count, robot_id: @robot_id,
      embedding: nil, metadata: metadata
    )
    node_id = result[:node_id]

    if result[:is_new]
      HTM.logger.info "Node #{node_id} created for robot #{@robot_name} (#{token_count} tokens)"
      enqueue_background_jobs(node_id, tags: tags, metadata: metadata)
    else
      rc = result[:robot_node].remember_count
      HTM.logger.info "Node #{node_id} already exists, linked to robot #{@robot_name} (remember_count: #{rc})"
      handle_existing_node_tags(node_id, tags)
    end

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
  # @return [Array<String>, Array<Hash>] Content strings (raw: false) or full node hashes (raw: true)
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
  # @example Filter by metadata
  #   memories = htm.recall("preferences", metadata: { source: "user" })
  #   memories = htm.recall("decisions", metadata: { confidence: 0.9, type: "architectural" })
  #
  def recall(topic, timeframe: nil, limit: 20, strategy: :fulltext, with_relevance: false, query_tags: [], raw: false, metadata: {})
    # Validate inputs
    validate_timeframe!(timeframe)
    validate_positive_integer!(limit, "limit")
    validate_recall_strategy!(strategy)
    validate_array!(query_tags, "query_tags")
    validate_metadata!(metadata)

    # Normalize timeframe and potentially extract from query
    search_query = topic
    normalized_timeframe = if timeframe == :auto
                             result = HTM::Timeframe.normalize(:auto, query: topic)
                             search_query = result.query  # Use cleaned query for search
                             result.timeframe
                           else
                             HTM::Timeframe.normalize(timeframe)
                           end

    # Use relevance-based search if requested
    nodes = if with_relevance
              @long_term_memory.search_with_relevance(
                timeframe: normalized_timeframe,
                query: search_query,
                query_tags: query_tags,
                limit: limit,
                embedding_service: %i[vector hybrid].include?(strategy) ? HTM : nil,
                metadata: metadata
              )
            else
              # Perform standard RAG-based retrieval
              case strategy
              when :vector
                # Vector search using query embedding
                @long_term_memory.search(
                  timeframe: normalized_timeframe,
                  query: search_query,
                  limit: limit,
                  embedding_service: HTM,
                  metadata: metadata
                )
              when :fulltext
                @long_term_memory.search_fulltext(
                  timeframe: normalized_timeframe,
                  query: search_query,
                  limit: limit,
                  metadata: metadata
                )
              when :hybrid
                # Hybrid search combining vector + fulltext
                @long_term_memory.search_hybrid(
                  timeframe: normalized_timeframe,
                  query: search_query,
                  limit: limit,
                  embedding_service: HTM,
                  metadata: metadata
                )
              end
            end

    # Add to working memory (evict if needed)
    nodes.each do |node|
      add_to_working_memory(node)
    end

    update_robot_activity

    # Return full nodes or just content based on raw parameter
    raw ? nodes : nodes.map { |node| node['content'] }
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
  def forget(node_id, soft: true, confirm: false)
    validate_positive_integer!(node_id, "node_id")

    # Permanent delete requires confirmation
    if !soft && confirm != :confirmed
      raise ArgumentError, "Permanent deletion requires confirm: :confirmed"
    end

    # Verify node exists (including soft-deleted for restore scenarios)
    node = HTM::Models::Node.with_deleted.first(id: node_id)
    raise HTM::NotFoundError, "Node not found: #{node_id}" unless node

    if soft
      # Soft delete - mark as deleted but keep in database
      node.soft_delete!
      @long_term_memory.clear_cache!  # Invalidate cache since node is no longer visible
      HTM.logger.info "Node #{node_id} soft deleted"
    else
      # Permanent delete (also invalidates cache internally)
      @long_term_memory.delete(node_id)
      HTM.logger.info "Node #{node_id} permanently deleted"
    end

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
  def forget_content(content_substring, soft: true, confirm: false)
    raise ArgumentError, "Content substring cannot be blank" if content_substring.to_s.strip.empty?

    # Permanent delete requires confirmation
    if !soft && confirm != :confirmed
      raise ArgumentError, "Permanent deletion requires confirm: :confirmed"
    end

    # Find all nodes containing the substring (case-insensitive)
    matching_nodes = HTM::Models::Node.where(Sequel.ilike(:content, "%#{HTM::SqlBuilder.sanitize_like_pattern(content_substring)}%"))
    node_ids = matching_nodes.select_map(:id)

    if node_ids.empty?
      HTM.logger.info "No nodes found containing: #{content_substring}"
      return []
    end

    # Delete each matching node
    node_ids.each do |node_id|
      forget(node_id, soft: soft, confirm: confirm)
    end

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
    validate_positive_integer!(node_id, "node_id")

    # Find including soft-deleted nodes
    node = HTM::Models::Node.with_deleted.first(id: node_id)
    raise HTM::NotFoundError, "Node not found: #{node_id}" unless node

    unless node.deleted?
      raise ArgumentError, "Node #{node_id} is not soft-deleted"
    end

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
  def purge_deleted(older_than:, confirm: false)
    raise ArgumentError, "Purge requires confirm: :confirmed" unless confirm == :confirmed

    count = HTM::Models::Node.purge_deleted(older_than: older_than)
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

  # Load a single file into long-term memory
  #
  # Reads a text-based file (starting with markdown), chunks it by paragraph,
  # and stores each chunk as a node. YAML frontmatter is parsed and stored on
  # the file source (HTM::Models::FileSource#frontmatter), not in chunk text.
  #
  # @param path [String] Path to file
  # @param force [Boolean] Force re-sync even if mtime unchanged (default: false)
  # @return [Hash] Result with keys:
  #   - :file_path [String] Absolute path to file
  #   - :chunks_created [Integer] Number of new chunks created
  #   - :chunks_updated [Integer] Number of existing chunks updated
  #   - :chunks_deleted [Integer] Number of chunks soft-deleted
  #   - :skipped [Boolean] True if file was unchanged and skipped
  #
  # @example Load a markdown file
  #   result = htm.load_file('/path/to/doc.md')
  #   # => { file_path: '/path/to/doc.md', chunks_created: 5, ... }
  #
  # @example Force re-sync even if unchanged
  #   result = htm.load_file('/path/to/doc.md', force: true)
  #
  def load_file(path, force: false)
    loader = HTM::Loaders::MarkdownLoader.new(self)
    result = loader.load_file(path, force: force)

    update_robot_activity unless result[:skipped]
    result
  end

  # Load all matching files from a directory into long-term memory
  #
  # @param path [String] Directory path
  # @param pattern [String] Glob pattern (default: '**/*.md')
  # @param force [Boolean] Force re-sync even if unchanged (default: false)
  # @return [Array<Hash>] Results for each file
  #
  # @example Load all markdown files recursively
  #   results = htm.load_directory('/path/to/docs')
  #
  # @example Load only top-level markdown files
  #   results = htm.load_directory('/path/to/docs', pattern: '*.md')
  #
  def load_directory(path, pattern: '**/*.md', force: false)
    loader = HTM::Loaders::MarkdownLoader.new(self)
    results = loader.load_directory(path, pattern: pattern, force: force)

    # Update activity if any files were processed
    if results.any? { |r| !r[:skipped] && !r[:error] }
      update_robot_activity
    end

    results
  end

  # Get all nodes loaded from a specific file
  #
  # @param file_path [String] Path to the source file
  # @return [Array<HTM::Models::Node>] Nodes from this file, ordered by chunk_position
  #
  # @example
  #   nodes = htm.nodes_from_file('/path/to/doc.md')
  #   nodes.each { |node| puts node.content }
  #
  def nodes_from_file(file_path)
    source = HTM::Models::FileSource.by_path(file_path).first
    return [] unless source

    HTM::Models::Node.from_source(source.id).all
  end

  # Unload a file (soft-delete all its chunks and remove source record
  # in one transaction)
  #
  # @param file_path [String] Path to the source file
  # @return [Integer] Number of nodes soft-deleted
  #
  # @example
  #   count = htm.unload_file('/path/to/doc.md')
  #   puts "Unloaded #{count} chunks"
  #
  def unload_file(file_path)
    source = HTM::Models::FileSource.by_path(file_path).first
    return 0 unless source

    # Capture chunk node ids before unload! soft-deletes them, so we can
    # evict them from working memory (mirrors #forget).
    node_ids = source.nodes_dataset.select_map(:id)

    count = source.unload!
    @long_term_memory.clear_cache!

    node_ids.each { |id| @working_memory.remove(id) }

    update_robot_activity
    count
  end

  private

  def register_robot
    @long_term_memory.register_robot(@robot_name)
  end

  def update_robot_activity
    @long_term_memory.update_robot_activity(@robot_id)
  end

  def validate_remember_content!(content)
    return unless content.bytesize > MAX_VALUE_LENGTH
    raise ValidationError, "Content exceeds maximum size (#{MAX_VALUE_LENGTH} bytes)"
  end

  def validate_remember_tags!(tags)
    validate_array!(tags, "tags")
    tags.each do |tag|
      next if tag.is_a?(String) && tag.match?(/\A[a-z0-9-]+(:[a-z0-9-]+)*\z/)
      raise ValidationError, "Invalid tag format: #{tag.inspect}. Tags must be lowercase alphanumeric with hyphens, separated by colons."
    end
  end

  def enqueue_background_jobs(node_id, tags:, metadata:)
    enqueue_embedding_job(node_id)
    enqueue_tags_job(node_id, manual_tags: tags)
    enqueue_propositions_job(node_id) if HTM.config.extract_propositions && !metadata[:is_proposition]
  end

  def handle_existing_node_tags(node_id, tags)
    return unless tags.any?
    HTM::Models::Node[node_id].add_tags(tags)
    HTM.logger.info "Added #{tags.length} manual tags to existing node #{node_id}"
  end

  def store_in_working_memory(node_id, content, token_count:, robot_node:)
    unless @working_memory.has_space?(token_count)
      evicted      = @working_memory.evict_to_make_space(token_count)
      evicted_keys = evicted.map { |n| n[:key] }
      @long_term_memory.mark_evicted(robot_id: @robot_id, node_ids: evicted_keys) if evicted_keys.any?
    end
    @working_memory.add(node_id, content, token_count: token_count, access_count: 0)
    robot_node.update(working_memory: true)
  end

  def enqueue_embedding_job(node_id)
    # Enqueue embedding generation using configured job backend
    # Job will use HTM.embed which delegates to configured embedding_generator
    HTM::JobAdapter.enqueue(HTM::Jobs::GenerateEmbeddingJob, node_id: node_id)
  rescue StandardError => e
    HTM.logger.error "Failed to enqueue embedding job for node #{node_id}: #{e.message}"
  end

  def enqueue_tags_job(node_id, manual_tags: [])
    # Add manual tags immediately if provided (including all parent tags)
    # For "database:postgresql:extensions", this creates and associates:
    # - "database"
    # - "database:postgresql"
    # - "database:postgresql:extensions"
    if manual_tags.any?
      manual_tags.each do |tag_name|
        HTM::Models::Tag.find_or_create_with_ancestors(tag_name).each do |tag|
          HTM::Models::NodeTag.link(node_id: node_id, tag_id: tag.id)
        end
      end
    end

    # Enqueue tag generation using configured job backend
    # Job will use HTM.extract_tags which delegates to configured tag_extractor
    HTM::JobAdapter.enqueue(HTM::Jobs::GenerateTagsJob, node_id: node_id)
  rescue StandardError => e
    HTM.logger.error "Failed to enqueue tags job for node #{node_id}: #{e.message}"
  end

  def enqueue_propositions_job(node_id)
    # Enqueue proposition extraction using configured job backend
    # Job will use HTM.extract_propositions which delegates to configured proposition_extractor
    HTM::JobAdapter.enqueue(HTM::Jobs::GeneratePropositionsJob, node_id: node_id, robot_id: @robot_id)
  rescue StandardError => e
    HTM.logger.error "Failed to enqueue propositions job for node #{node_id}: #{e.message}"
  end

  def add_to_working_memory(node)
    # Convert token_count to integer (may be String from database/cache)
    token_count = node['token_count'].to_i
    access_count = (node['access_count'] || 0).to_i
    last_accessed = node['last_accessed'] ? Time.parse(node['last_accessed'].to_s) : nil
    node_id = node['id']

    unless @working_memory.has_space?(token_count)
      # Evict to make space
      evicted = @working_memory.evict_to_make_space(token_count)
      evicted_keys = evicted.map { |n| n[:key] }
      @long_term_memory.mark_evicted(robot_id: @robot_id, node_ids: evicted_keys) if evicted_keys.any?
    end

    # Add to in-memory working memory
    @working_memory.add(
      node_id,
      node['content'],
      token_count: token_count,
      access_count: access_count,
      last_accessed: last_accessed,
      from_recall: true
    )

    # Mark node as in working memory in the robot_nodes join table
    robot_node = HTM::Models::RobotNode.first(robot_id: @robot_id, node_id: node_id)
    robot_node&.update(working_memory: true)
  end

  # Validation helper methods

  def validate_array!(array, name, max_size: MAX_ARRAY_SIZE)
    raise ValidationError, "#{name} must be an Array" unless array.is_a?(Array)
    raise ValidationError, "#{name} too large (max #{max_size} items)" if array.size > max_size
  end

  def validate_recall_strategy!(strategy)
    raise ValidationError, "Strategy must be a Symbol" unless strategy.is_a?(Symbol)
    return if VALID_RECALL_STRATEGIES.include?(strategy)
    raise ValidationError, "Invalid strategy: #{strategy}. Must be one of #{VALID_RECALL_STRATEGIES.join(', ')}"
  end

  def validate_timeframe!(timeframe)
    return if HTM::Timeframe.valid?(timeframe)
    raise ValidationError, "Invalid timeframe type: #{timeframe.class}. " \
                           "Expected nil, Range, Array<Range>, Date, DateTime, Time, String, or :auto"
  end

  def validate_positive_integer!(value, name)
    raise ValidationError, "#{name} must be a positive Integer" unless value.is_a?(Integer) && value.positive?
  end

  def validate_metadata!(metadata)
    raise ValidationError, "Metadata must be a Hash" unless metadata.is_a?(Hash)

    # Ensure all keys are strings or symbols (will be converted to strings in JSON)
    metadata.each_key do |key|
      unless key.is_a?(String) || key.is_a?(Symbol)
        raise ValidationError, "Metadata keys must be strings or symbols"
      end
    end
  end

  # ===========================================================================
  # Class Methods
  # ===========================================================================

  class << self
    # Get current configuration (singleton)
    #
    # @return [HTM::Config]
    #
    def config
      @config ||= Config.new
    end

    # Alias for backward compatibility
    alias configuration config

    # Configure HTM
    #
    # @yield [config] Configuration object
    # @yieldparam config [HTM::Config]
    #
    # @example Custom configuration
    #   HTM.configure do |config|
    #     config.embedding_generator = ->(text) { MyEmbedder.embed(text) }
    #     config.tag_extractor = ->(text, ontology) { MyTagger.extract(text, ontology) }
    #   end
    #
    # @example Default configuration
    #   HTM.configure  # Uses RubyLLM defaults
    #
    def configure
      yield(config) if block_given?
      config.validate!
      config
    end

    # Reset configuration to defaults
    def reset_configuration!
      @config = nil
    end

    # Get current environment
    #
    # @return [String] Current environment name
    #
    def env
      Config.env
    end

    # Check if running in test environment
    #
    # @return [Boolean]
    #
    def test?
      env == 'test'
    end

    # Check if running in development environment
    #
    # @return [Boolean]
    #
    def development?
      env == 'development'
    end

    # Check if running in production environment
    #
    # @return [Boolean]
    #
    def production?
      env == 'production'
    end

    # Generate embedding using EmbeddingService
    #
    # @param text [String] Text to embed
    # @return [Array<Float>] Embedding vector as returned by the provider
    #
    def embed(text)
      result = HTM::EmbeddingService.generate(text)
      result[:embedding]
    end

    # Extract tags using TagService
    #
    # @param text [String] Text to analyze
    # @param existing_ontology [Array<String>] Sample of existing tags for context
    # @return [Array<String>] Extracted and validated tag names
    #
    def extract_tags(text, existing_ontology: [])
      HTM::TagService.extract(text, existing_ontology: existing_ontology)
    end

    # Extract propositions using PropositionService
    #
    # @param text [String] Text to analyze
    # @return [Array<String>] Extracted atomic propositions
    #
    def extract_propositions(text)
      HTM::PropositionService.extract(text)
    end

    # Count tokens using configured counter
    #
    # @param text [String] Text to count tokens for
    # @return [Integer] Token count
    #
    def count_tokens(text)
      config.token_counter.call(text)
    rescue StandardError => e
      raise HTM::ValidationError, "Token counting failed: #{e.message}"
    end

    # Get configured logger
    #
    # @return [Logger] Configured logger instance
    #
    def logger
      config.logger
    end
  end
end
