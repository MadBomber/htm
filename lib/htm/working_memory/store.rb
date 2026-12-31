# frozen_string_literal: true

class HTM
  class WorkingMemory
    # Unsynchronized node storage: entries by key plus their access order.
    # WorkingMemory wraps every call in its mutex.
    class Store
      def initialize
        @entries      = {}
        @access_order = []
      end

      # Stores an entry and marks it most recently accessed
      #
      # @param key [Object] Node identifier
      # @param entry [Entry]
      # @return [void]
      #
      def put(key, entry)
        @entries[key] = entry
        @access_order.delete(key)
        @access_order << key
      end

      # @param key [Object] Node identifier
      # @return [Boolean]
      def key?(key) = @entries.key?(key)

      # Removes an entry
      #
      # @param key [Object] Node identifier
      # @return [Entry, nil] The removed entry
      #
      def delete(key)
        @access_order.delete(key)
        @entries.delete(key)
      end

      # Removes every entry
      #
      # @return [void]
      #
      def clear
        @entries.clear
        @access_order.clear
      end

      # @return [Integer] Number of entries
      def size = @entries.size

      # @return [Integer] Total tokens across all entries
      def tokens = @entries.each_value.sum(&:token_count)

      # Removes entries in eviction order until at least needed_tokens are freed
      #
      # @param needed_tokens [Integer] Tokens to free
      # @param now [Time] Reference time for recency
      # @return [Array<Hash>] Evicted nodes as { key:, value: }
      #
      def evict(needed_tokens, now = Time.now)
        victims = eviction_keys(needed_tokens, now)
        victims.map { { key: it, value: delete(it).value } }
      end

      # Entries ordered for context assembly
      #
      # @param strategy [Symbol] :recent, :frequent or :balanced
      # @param now [Time] Reference time for recency
      # @return [Array<Entry>]
      # @raise [ArgumentError] for an unknown strategy
      #
      def ordered(strategy, now = Time.now) = ordered_pairs(strategy, now).map(&:last)

      # Like #ordered, with each entry's key: [[key, entry], ...]
      def ordered_pairs(strategy, now = Time.now)
        case strategy
        when :recent   then @access_order.reverse.filter_map { [it, @entries[it]] if @entries.key?(it) }
        when :frequent then sorted_pairs { -it.frequency }
        when :balanced then sorted_pairs { it.balanced_rank(now) }
        else
          raise ArgumentError, "Unknown strategy: #{strategy}. Use :recent, :frequent, or :balanced"
        end
      end

      private

      def sorted_pairs = @entries.sort_by { |_key, entry| yield entry }

      # Keys in eviction order, up to the first one that frees needed_tokens
      def eviction_keys(needed_tokens, now)
        ranked = sorted_pairs { it.eviction_rank(now) }
        ranked.first(WorkingMemory.count_to_reach(token_counts(ranked), needed_tokens)).map(&:first)
      end

      # @param pairs [Array<Array>] [key, entry] pairs
      # @return [Array<Integer>] the token count of each entry
      def token_counts(pairs) = pairs.map { it.last.token_count }
    end
  end
end
