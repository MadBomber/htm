# frozen_string_literal: true

class HTM
  class RobotGroup
    # Applies working memory change notifications from the group's channel to
    # the in-memory working memory of every member other than the robot that
    # made the change, and counts what it applied.
    class CacheSync
      # Handler method for each notification event
      HANDLERS = { added: :apply_added, evicted: :apply_evicted, cleared: :apply_cleared }.freeze

      # Working memory attributes of a node, as WorkingMemory#add_from_sync takes them
      #
      # @param node [HTM::Models::Node]
      # @return [Hash]
      def self.sync_attributes(node)
        { id: node.id, content: node.content, token_count: node.token_count || 0, created_at: node.created_at }
      end

      # @param members [RobotGroup::Membership]
      def initialize(members)
        @members = members
        @stats   = { nodes_synced: 0, evictions_synced: 0 }
        @mutex   = Mutex.new
      end

      # @return [Hash] Copy of { nodes_synced:, evictions_synced: }
      def stats
        @mutex.synchronize { @stats.dup }
      end

      # Applies one notification; unknown events are ignored
      #
      # @param event [Symbol] :added, :evicted or :cleared
      # @param node_id [Integer, nil] Affected node (nil for :cleared)
      # @param origin_robot_id [Integer] Robot that made the change
      # @return [void]
      def handle(event, node_id, origin_robot_id)
        handler = HANDLERS[event]
        return unless handler

        @mutex.synchronize do
          memories = @members.others(origin_robot_id).map(&:working_memory)
          send(handler, memories, node_id)
        end
      end

      private

      def apply_added(memories, node_id)
        node = HTM::Models::Node.first(id: node_id)
        if node
          attributes = self.class.sync_attributes(node)
          memories.each { it.add_from_sync(**attributes) }
        end
        @stats[:nodes_synced] += 1
      end

      def apply_evicted(memories, node_id)
        memories.each { it.remove_from_sync(node_id) }
        @stats[:evictions_synced] += 1
      end

      def apply_cleared(memories, _node_id)
        memories.each(&:clear_from_sync)
      end
    end
  end
end
