# frozen_string_literal: true

require "time"

class HTM
  class WorkingMemory
    # Seconds in an hour; recency decays on an hourly scale
    SECONDS_PER_HOUR = 3600.0

    # A node held in working memory.
    #
    # origin records how the node arrived: :local (added by this robot),
    # :recall (pulled in from long-term memory) or :sync (another robot in
    # the group added it).
    Entry = Data.define(:value, :token_count, :access_count, :last_accessed, :added_at, :origin) do
      # Builds an entry from a node row returned by a long-term memory search.
      # Counts may arrive as Strings (from the database or cache); a missing
      # last_accessed means "now".
      #
      # @param row [Hash] Node row with String keys
      # @return [Entry]
      def self.recalled(row)
        now  = Time.now
        last = row['last_accessed']
        new(value: row['content'], token_count: row['token_count'].to_i, access_count: row['access_count'].to_i,
            last_accessed: last ? Time.parse(last.to_s) : now, added_at: now, origin: :recall)
      end

      # @return [Integer] Access count, treating nil as zero
      def frequency = access_count || 0

      # @param now [Time] Reference time
      # @return [Float] Seconds since the node was last accessed (or added)
      def age(now) = now - (last_accessed || added_at)

      # @param now [Time] Reference time
      # @return [Float] 1.0 for a node accessed just now, decaying hourly toward 0
      def recency(now) = 1.0 / (1 + (age(now) / SECONDS_PER_HOUR))

      # Sort key for eviction (ascending sort; evicted first comes first).
      # Rarely and long-ago accessed entries score lowest, so they go first.
      #
      # @param now [Time] Reference time
      # @return [Float]
      def eviction_rank(now) = Math.log(1 + frequency) + recency(now)

      # Sort key for the :balanced context strategy (ascending sort)
      #
      # @param now [Time] Reference time
      # @return [Float]
      def balanced_rank(now) = -(Math.log(1 + frequency) * recency(now))
    end
  end
end
