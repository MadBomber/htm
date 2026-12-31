# frozen_string_literal: true

class HTM
  class RobotGroup
    # How RobotGroup#transfer_working_memory was asked to transfer:
    # clear_source clears the source robot's working memory afterwards.
    TransferOptions = Data.define(:clear_source)

    # The group's shared working memory as recorded in the database: the
    # robot_nodes rows whose working_memory flag is set for group members.
    class WorkingMemoryLedger
      # Clears the working memory flags of the given robots
      #
      # @param robot_ids [Array<Integer>]
      # @return [Integer] Number of flags cleared
      def self.release(robot_ids)
        HTM::Models::RobotNode.where(robot_id: robot_ids, working_memory: true).update(working_memory: false)
      end

      # @param robot_id [Integer]
      # @return [Array<Integer>] IDs of the nodes in that robot's working memory
      def self.node_ids_for(robot_id)
        HTM::Models::RobotNode.where(robot_id: robot_id, working_memory: true).select_map(:node_id)
      end

      # Puts nodes in the working memory of robots, in one statement: a
      # missing robot_nodes row is created, a soft-deleted one restored, and
      # one already in working memory left as it is
      #
      # @param robot_ids [Array<Integer>]
      # @param node_ids [Array<Integer>]
      # @return [Integer] Number of rows created or changed
      def self.flag(robot_ids, node_ids)
        now  = Time.now
        rows = robot_ids.product(node_ids).map do |robot_id, node_id|
          { robot_id:, node_id:, working_memory: true, created_at: now, updated_at: now }
        end
        return 0 if rows.empty?

        links = Sequel[:robot_nodes]
        HTM.db[:robot_nodes].returning(:id).insert_conflict(
          target: %i[robot_id node_id], update: { working_memory: true, updated_at: now, deleted_at: nil },
          update_where: Sequel.~(links[:deleted_at] => nil) | { links[:working_memory] => false }
        ).multi_insert(rows, return: :primary_key).size
      end

      # Flags, for one robot, every node in another robot's working memory
      #
      # @param from_id [Integer] Source robot ID
      # @param to_id [Integer] Target robot ID
      # @return [Integer] Number of nodes in the source's working memory
      def self.copy(from_id, to_id)
        node_ids = node_ids_for(from_id)
        flag([to_id], node_ids)
        node_ids.size
      end

      # @param members [RobotGroup::Membership]
      def initialize(members)
        @members = members
      end

      # @return [Sequel::Dataset] Nodes in any member's working memory, newest first
      def contents
        HTM::Models::Node.where(id: shared_node_ids).order(Sequel.desc(:created_at))
      end

      # @return [Integer] Number of working memory flags cleared for all members
      def clear = self.class.release(@members.member_ids)

      # @return [Boolean] true when every member's working memory holds the same nodes
      def in_sync?
        member_ids = @members.member_ids
        return true if member_ids.length <= 1

        member_ids.map { self.class.node_ids_for(it).sort }.uniq.length == 1
      end

      # Flags, for one robot, every node another member has in working memory
      #
      # @param robot_id [Integer]
      # @return [Integer] Number of nodes newly flagged
      def sync_robot(robot_id)
        self.class.flag([robot_id], shared_node_ids(except: robot_id))
      end

      # Flags a node in the working memory of every member except one
      #
      # @param node_id [Integer]
      # @param except [Integer] Robot that already has it
      # @return [void]
      def share(node_id, except:)
        self.class.flag(@members.member_ids - [except], [node_id])
      end

      # Flags, for one robot, every node in another robot's working memory
      #
      # @param from_id [Integer] Source robot
      # @param to_id [Integer] Destination robot
      # @param options [TransferOptions]
      # @return [Integer] Number of nodes transferred
      def transfer(from_id, to_id, options)
        ledger = self.class
        count  = ledger.copy(from_id, to_id)
        ledger.release([from_id]) if options.clear_source
        count
      end

      private

      def shared_node_ids(except: nil)
        HTM::Models::RobotNode
          .where(robot_id: @members.member_ids, working_memory: true)
          .exclude(robot_id: except)
          .distinct
          .select_map(:node_id)
      end
    end
  end
end
