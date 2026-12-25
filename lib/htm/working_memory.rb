# frozen_string_literal: true

require_relative "namespace"
require_relative "working_memory/entry"
require_relative "working_memory/store"

class HTM
  # Working Memory - Token-limited active context for immediate LLM use
  #
  # WorkingMemory manages the active conversation context within token limits.
  # When full, it evicts less important or older nodes back to long-term storage.
  #
  # Thread Safety: All public methods are protected by a mutex to ensure
  # safe concurrent access from multiple threads. The node bookkeeping
  # itself lives in {Store}, which is not thread-safe on its own.
  #
  class WorkingMemory
    attr_reader :max_tokens, :namespace

    # Values of entries, in order, that fit within a token budget. Stops at
    # the first entry that would exceed it.
    #
    # @param entries [Array<Entry>] Ordered entries
    # @param budget [Integer] Maximum total tokens
    # @return [Array<String>] Entry values
    #
    def self.fit_to_budget(entries, budget)
      used = 0
      entries.take_while { (used += it.token_count) <= budget }.map(&:value)
    end

    # How many leading token counts it takes to reach a target. Counts are
    # taken until their sum is at least the target.
    #
    # @param counts [Array<Integer>] Token counts, in eviction order
    # @param target [Integer] Tokens needed
    # @return [Integer] Number of leading counts to take
    #
    def self.count_to_reach(counts, target)
      freed = 0
      counts.take_while { freed < target && (freed += it) }.size
    end

    # Initialize working memory
    #
    # @param max_tokens [Integer] Maximum tokens allowed in working memory
    # @param namespace [String, nil] where profiles and the nodes of {#restore} are looked up
    #   (nil: the current one at each call, see HTM::Namespace)
    #
    def initialize(max_tokens:, namespace: nil)
      @max_tokens = max_tokens
      @namespace = namespace
      @store = Store.new
      @mutex = Mutex.new
    end

    # Add a node to working memory
    #
    # @param key [String] Node identifier
    # @param value [String] Node content
    # @param token_count [Integer] Number of tokens in this node
    # @param access_count [Integer] Access count from long-term memory (default: 0)
    # @return [void]
    #
    def add(key, value, token_count:, access_count: 0)
      now = Time.now
      add_entry(key, Entry.new(value:, token_count:, access_count:, last_accessed: now, added_at: now, origin: :local))
    end

    # Add a prepared entry, such as one recalled from long-term memory
    # (see {Entry.recalled})
    #
    # @param key [Object] Node identifier
    # @param entry [Entry] The node
    # @return [void]
    #
    def add_entry(key, entry)
      @mutex.synchronize { @store.put(key, entry) }
    end

    # Remove a node from working memory
    #
    # @param key [String] Node identifier
    # @return [void]
    #
    def remove(key)
      @mutex.synchronize { @store.delete(key) }
    end

    # Remove several nodes from working memory
    #
    # @param keys [Array<Object>] Node identifiers
    # @return [void]
    #
    def remove_all(keys)
      @mutex.synchronize { keys.each { @store.delete(it) } }
    end

    # Which of the given nodes are in working memory
    #
    # @param keys [Array<Object>] Node identifiers
    # @return [Array<Object>]
    #
    def held(keys)
      @mutex.synchronize { keys.select { @store.key?(it) } }
    end

    # Check if there's space for a node
    #
    # @param token_count [Integer] Number of tokens needed
    # @return [Boolean] true if space available
    #
    def has_space?(token_count)
      @mutex.synchronize { @store.tokens + token_count <= @max_tokens }
    end

    # Evict nodes to make space
    #
    # Uses LFU + LRU strategy: Least Frequently Used + Least Recently Used,
    # combining access count and time since last access into one score.
    #
    # @param needed_tokens [Integer] Number of tokens needed
    # @return [Array<Hash>] Evicted nodes
    #
    def evict_to_make_space(needed_tokens)
      @mutex.synchronize { @store.evict(needed_tokens) }
    end

    # Assemble context string for LLM
    #
    # @param strategy [Symbol] Assembly strategy (:recent, :frequent, :balanced)
    #   - :recent - Most recently accessed (LRU)
    #   - :frequent - Most frequently accessed (LFU)
    #   - :balanced - Combines frequency × recency
    # @param max_tokens [Integer] Optional token limit (default: this memory's limit)
    # @param profile [HTM::Profile, HTM::Models::Entity, Integer, String, nil] An entity
    #   (record, id, name or alias) or its profile. The profile goes first, ahead
    #   of every memory (see HTM::Profile#to_context). It is not a node of
    #   working memory, so eviction never touches it, and its tokens are taken
    #   from max_tokens before the memories are fitted. A profile too long for
    #   max_tokens is cut to the whole entries that fit, in context order
    #   (identity, instruction, relationship, attribute), a warning is logged,
    #   and no memory is added: the profile outranks every memory, so a memory
    #   never takes room an entry of the profile could not get. max_tokens is
    #   never exceeded. A profile with no active entry adds nothing. Without
    #   profile: the context is the memories alone, exactly as before.
    # @raise [HTM::NotFoundError, HTM::EntityError] for a profile: naming no
    #   entity, or several
    # @return [String] Assembled context. Each node is prefixed with how it
    #   is known and when, e.g. "[stated 2026-11-21]" or
    #   "[inferred from #88, 2026-11-22, confidence 0.60]" (see
    #   HTM::Epistemics.labels). A node retired since it entered working
    #   memory (superseded, merged, archived) also gets a note saying so,
    #   e.g. "(superseded by #41 on 2026-03-03: moved)".
    #
    def assemble_context(strategy:, max_tokens: @max_tokens, profile: nil)
      return under_profile(profile, strategy:, max_tokens:) if profile

      pairs = @mutex.synchronize { @store.ordered_pairs(strategy) }
      klass = self.class
      klass.fit_to_budget(klass.with_prefixes(pairs), max_tokens).join("\n\n")
    end

    # The context with a profile at its head: the profile's block, then the
    # memories that fit what is left of the budget. A profile cut to fit the
    # budget is the whole context.
    #
    # @param profile [HTM::Profile, HTM::Models::Entity, Integer, String] see #assemble_context
    # @param strategy [Symbol]
    # @param max_tokens [Integer]
    # @return [String]
    #
    def under_profile(profile, strategy:, max_tokens:)
      HTM::Profile.for(profile).context_block(max_tokens).ahead_of(max_tokens) do |remaining|
        assemble_context(strategy:, max_tokens: remaining)
      end
    end

    # Each entry with the notes of context_prefixes put before its value
    #
    # @param pairs [Array<Array>] [key, entry] in context order
    # @return [Array] the entries
    #
    def self.with_prefixes(pairs)
      prefixes = context_prefixes(pairs.map(&:first))
      pairs.map do |key, entry|
        prefix = prefixes.filter_map { it[key] }
        prefix.empty? ? entry : entry.with(value: [*prefix, entry.value].join(' '))
      end
    end

    # The notes assemble_context puts before each node's text
    #
    # @param keys [Array] working-memory keys (node ids)
    # @return [Array<Hash>] knowledge_labels and retirement_notes for +keys+
    #
    # Of any namespace: the nodes are in this memory because a recall was told to read there.
    def self.context_prefixes(keys)
      HTM::Namespace.reading(HTM::Namespace::ALL) { [knowledge_labels(keys), retirement_notes(keys)] }
    end

    # Epistemic labels for the nodes among +keys+ (node ids); empty when
    # there are none or the database cannot be read
    #
    # @param keys [Array] working memory keys
    # @return [Hash{Integer => String}]
    #
    def self.knowledge_labels(keys)
      ids = keys.grep(Integer)
      return {} if ids.empty?

      HTM::Epistemics.labels(ids)
    rescue StandardError => e
      HTM.logger.debug "WorkingMemory: no knowledge labels (#{e.class}: #{e.message})"
      {}
    end

    # Timeline notes for the retired nodes among +keys+ (node ids); empty
    # when there are none or the database cannot be read
    #
    # @param keys [Array] working memory keys
    # @return [Hash{Integer => String}]
    #
    def self.retirement_notes(keys)
      ids = keys.grep(Integer)
      return {} if ids.empty?

      HTM::Timeline.retirement_notes(ids)
    rescue StandardError => e
      HTM.logger.debug "WorkingMemory: no retirement notes (#{e.class}: #{e.message})"
      {}
    end

    # Get current token count
    #
    # @return [Integer] Total tokens in working memory
    #
    def token_count
      @mutex.synchronize { @store.tokens }
    end

    # Get utilization percentage
    #
    # @return [Float] Percentage of working memory used
    #
    def utilization_percentage = (token_count.to_f / @max_tokens * 100).round(2)

    # Get node count
    #
    # @return [Integer] Number of nodes in working memory
    #
    def node_count
      @mutex.synchronize { @store.size }
    end

    # Clear all nodes from working memory
    #
    # @return [void]
    #
    def clear
      @mutex.synchronize { @store.clear }
    end

    # ===========================================================================
    # Sync Methods (for inter-robot coordination via LISTEN/NOTIFY)
    # ===========================================================================

    # Add a node from sync notification (bypasses normal add flow)
    #
    # Called by RobotGroup when another robot adds to working memory.
    # Does not trigger notifications to avoid infinite loops.
    #
    # @param id [Integer] Node database ID
    # @param content [String] Node content
    # @param token_count [Integer] Token count
    # @param created_at [Time] When node was created
    # @return [void]
    #
    def add_from_sync(id:, content:, token_count:, created_at:)
      # Key on the integer node id, as HTM#add_to_working_memory does
      key   = Integer(id)
      entry = Entry.new(value: content, token_count:, access_count: 0,
                        last_accessed: Time.now, added_at: created_at, origin: :sync)
      @mutex.synchronize { @store.put(key, entry) unless @store.key?(key) }
    end

    # Remove a node from sync notification
    #
    # Called by RobotGroup when another robot evicts from working memory.
    #
    # @param node_id [Integer] Node database ID
    # @return [void]
    #
    def remove_from_sync(node_id) = remove(Integer(node_id))

    # Clear all nodes from sync notification
    #
    # Called by RobotGroup when another robot clears working memory.
    #
    # @return [void]
    #
    def clear_from_sync = clear

    # Refill from the database: the nodes it marks as in +robot_id+'s
    # working memory, oldest first, while they fit the token budget. A new
    # process (the MCP server, the command line) calls this to pick up the
    # context a robot built up earlier.
    #
    # @param robot_id [Integer]
    # @return [Integer] nodes now in working memory
    #
    def restore(robot_id)
      self.class.restorable_entries(robot_id).each do |entry|
        add_from_sync(**entry) if has_space?(entry[:token_count])
      end
      node_count
    end

    # The nodes a robot's working memory held, as add_from_sync arguments,
    # least recently remembered first
    #
    # @param robot_id [Integer]
    # @return [Array<Hash>] { id:, content:, token_count:, created_at: }
    #
    def self.restorable_entries(robot_id)
      HTM::Models::RobotNode.where(robot_id:).in_working_memory
                            .eager(:node).order(:last_remembered_at).all
                            .filter_map(&:node).map do |node|
        { id: node.id, content: node.content, token_count: node.token_count.to_i, created_at: node.created_at }
      end
    end

    # The methods that read the database
    HTM::Namespace::Bound.wrap(self, %i[assemble_context restore])
  end
end
