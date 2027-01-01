# frozen_string_literal: true

require 'lru_redux'
require_relative 'namespace'
require_relative 'metadata_match'

class HTM
  # Thread-safe query result cache with TTL and statistics
  #
  # Provides LRU caching for expensive query results with:
  # - Configurable size and TTL
  # - Thread-safe statistics tracking
  # - Fast cache key generation (using Ruby's built-in hash)
  # - Selective cache invalidation by method type
  #
  # @example Create a cache
  #   cache = HTM::QueryCache.new(size: 1000, ttl: 300)
  #
  # @example Use the cache
  #   result = cache.fetch(:search, timeframe, query, limit) do
  #     expensive_search_operation
  #   end
  #
  # @example Check statistics
  #   cache.stats
  #   # => { hits: 42, misses: 10, hit_rate: 80.77, size: 52 }
  #
  # @example Selective invalidation
  #   cache.invalidate_methods!(:search, :hybrid)  # Only invalidate search-related entries
  #
  class QueryCache
    attr_reader :enabled

    # The cached searches: what a change to memories, tags or entities makes stale
    SEARCHES = %i[search fulltext hybrid browse facets].freeze

    # How often each method's results were invalidated in this process. A
    # result is good only for the count it was computed under, so an
    # invalidation reaches the caches of all robots in the process, and a
    # search that was running at the time.
    module Generations
      @counts = Hash.new(0)
      @lock = Mutex.new

      # @param method [Symbol]
      # @return [Integer]
      def self.current(method) = @lock.synchronize { @counts[:all] + @counts[method] }

      # @param methods [Array<Symbol>] :all for every method
      # @return [void]
      def self.advance(methods)
        @lock.synchronize { methods.each { @counts[it] += 1 } }
      end
    end

    # A cached value and the generation it was computed under
    Entry = Data.define(:value, :generation)

    # Make the searches cached anywhere in this process stale
    #
    # @return [void]
    #
    def self.expire_searches = Generations.advance(SEARCHES)

    # Initialize a new query cache
    #
    # @param size [Integer] Maximum number of entries (default: 1000, use 0 to disable)
    # @param ttl [Integer] Time-to-live in seconds (default: 300)
    #
    def initialize(size: 1000, ttl: 300)
      @enabled = size.positive?
      @store = @enabled ? Store.new(size, ttl) : NullStore.new
    end

    # Fetch a value from cache or execute block
    #
    # @param method [Symbol] Method name for cache key
    # @param args [Array] Arguments for cache key
    # @yield Block that computes the value if not cached
    # @return [Object] Cached or computed value
    #
    def fetch(method, *, &)
      return yield unless @enabled

      @store.fetch(method, cache_key(method, *), &)
    end

    # Clear all cached entries, and make those of other caches in this process stale
    #
    # @return [void]
    #
    def clear!
      Generations.advance([:all])
      @store.clear
    end

    # Invalidate cache (alias for clear!)
    #
    # @return [void]
    #
    def invalidate!
      clear!
    end

    # Invalidate cache entries for specific methods only
    #
    # More efficient than full invalidation when only certain
    # types of cached data need to be refreshed. The entries of other caches
    # in this process become stale too.
    #
    # @param methods [Array<Symbol>] Method names to invalidate
    # @return [Integer] Number of this cache's entries dropped
    #
    def invalidate_methods!(*methods)
      Generations.advance(methods)
      @store.invalidate(methods)
    end

    # Get cache statistics
    #
    # @return [Hash, nil] Statistics hash or nil if disabled
    #
    def stats
      @store.stats
    end

    # Check if cache is enabled
    #
    # @return [Boolean]
    #
    def enabled?
      @enabled
    end

    private

    # Generate a cache key from method and arguments
    #
    # Uses Ruby's built-in hash method which is much faster than SHA-256.
    # The combination of method name and argument hash provides sufficient
    # uniqueness for cache keys while being ~10x faster than cryptographic hashing.
    #
    # @param method [Symbol] Method name
    # @param args [Array] Arguments
    # @return [String] Hash-based key
    #
    def cache_key(method, *args)
      # Build composite hash from all arguments
      args_hash = [HTM::Namespace.current, *args].map { KeyNormalizer.normalize(it) }.hash
      # Combine method and args into a single key
      "#{method}:#{args_hash}"
    end

    # The entries of an enabled cache: a TTL LRU cache, and hit/miss counts
    class Store
      # Telemetry operation name for each outcome
      OPERATIONS = { hits: 'hit', misses: 'miss' }.freeze

      # @param size [Integer] Maximum number of entries
      # @param ttl [Integer] Time-to-live in seconds
      #
      def initialize(size, ttl)
        @entries = LruRedux::TTL::ThreadSafeCache.new(size, ttl)
        @mutex = Mutex.new
        @counts = { hits: 0, misses: 0 }
      end

      # The value cached under +key+, else the block's value, cached under +key+
      #
      # @param method [Symbol] Method the key belongs to
      # @param key [String] Cache key
      # @yield Computes the value on a miss
      # @return [Object]
      #
      def fetch(method, key)
        generation = Generations.current(method)
        cached = @entries[key]
        hit = cached&.generation == generation
        record(hit ? :hits : :misses)
        return cached.value if hit

        yield.tap { |value| @entries[key] = Entry.new(value:, generation:) if value }
      end

      # Count a hit or a miss, here and in telemetry
      #
      # @param outcome [Symbol] :hits or :misses
      # @return [void]
      #
      def record(outcome)
        @mutex.synchronize { @counts[outcome] += 1 }
        HTM::Telemetry.cache_operations.add(1, attributes: { 'operation' => OPERATIONS.fetch(outcome) })
      end

      # @return [void]
      #
      def clear = @entries.clear

      # Drop the entries cached by +methods+
      #
      # @param methods [Array<Symbol>] Method names
      # @return [Integer] Number of keys dropped
      #
      def invalidate(methods)
        prefixes = methods.map { "#{it}:" }
        keys = @entries.to_a.map(&:first).select { it.start_with?(*prefixes) }
        keys.each { @entries.delete(it) }
        keys.size
      end

      # @return [Hash] hits:, misses:, hit_rate: (percent), size:
      #
      def stats
        hits, misses = @counts.values_at(:hits, :misses)
        total = hits + misses
        hit_rate = total.positive? ? (hits.to_f / total * 100).round(2) : 0.0

        { hits:, misses:, hit_rate:, size: @entries.count }
      end
    end

    # The entries of a disabled cache: nothing is stored or counted
    class NullStore
      # @return [void]
      def clear; end

      # @param _methods [Array<Symbol>] Method names
      # @return [Integer] 0
      def invalidate(_methods) = 0

      # @return [nil]
      def stats = nil
    end

    # Turns cache key arguments into strings
    #
    # Uses type-safe serialization to prevent cache poisoning via malicious to_s.
    # Only known safe types are serialized; unknown types include class name.
    # Text is quoted and escaped: none can read like the values around it.
    module KeyNormalizer
      class << self
        # Normalize an argument for cache key generation
        #
        # @param arg [Object] Argument to normalize
        # @return [String] Normalized string representation
        #
        def normalize(arg)
          case arg
          when Range
            # Use normalized form for range endpoints
            "Range:#{normalize(arg.begin)}#{'-' if arg.exclude_end?}-#{normalize(arg.end)}"
          when Array
            # Recursively normalize array elements
            "Array:[#{arg.map { normalize(it) }.join(',')}]"
          when HTM::Namespace::Scope
            "Namespace:#{normalize(arg.reads)}"
          when Hash
            "Hash:{#{normalize_pairs(arg).join(',')}}"
          when HTM::MetadataMatch
            "MetadataMatch:#{normalize(arg.wanted)}"
          else
            normalize_scalar(arg)
          end
        end

        # @param hash [Hash] Hash argument
        # @return [Array<String>] "key=>value" pairs, sorted by key for
        #   deterministic ordering, with keys and values normalized
        #
        def normalize_pairs(hash)
          hash.sort_by { |key, _| key.to_s }.map { |key, value| "#{normalize(key)}=>#{normalize(value)}" }
        end

        # @param arg [Object] Argument that is not a Range, Array or Hash
        # @return [String] Normalized string representation
        #
        def normalize_scalar(arg)
          type = arg.class
          case arg
          when nil then "nil"
          when Integer, Float then "#{type}:#{arg}"
          when String, Symbol then "#{type}:#{arg.inspect}"
          when TrueClass, FalseClass then "Bool:#{arg}"
          when Time, DateTime then "Time:#{arg.to_i}"
          when Date then "Date:#{arg.iso8601}"
          else
            # Unknown types: use class name and object_id to prevent collision
            # Don't rely on to_s which could be maliciously overridden
            "#{type}##{arg.object_id}"
          end
        end
      end
    end
  end
end
