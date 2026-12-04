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

      # The robot_nodes row linking a robot and a node; a new unsaved row if none exists
      #
      # @param robot_id [Integer]
      # @param node_id [Integer]
      # @return [HTM::Models::RobotNode]
      def self.robot_node(robot_id, node_id)
        model = HTM::Models::RobotNode
        model.first(robot_id: robot_id, node_id: node_id) || model.new(robot_id: robot_id, node_id: node_id)
      end

      # Puts a node in a robot's working memory, creating the robot_nodes row if needed
      #
      # @param robot_id [Integer]
      # @param node_id [Integer]
      # @return [HTM::Models::RobotNode]
      def self.flag(robot_id, node_id)
        robot_node(robot_id, node_id).set(working_memory: true).save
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
        ledger  = self.class
        pending = shared_node_ids(except: robot_id).map { ledger.robot_node(robot_id, it) }.reject(&:working_memory)
        pending.each { it.set(working_memory: true).save }
        pending.size
      end

      # Flags a node in the working memory of every member except one
      #
      # @param node_id [Integer]
      # @param except [Integer] Robot that already has it
      # @return [void]
      def share(node_id, except:)
        (@members.member_ids - [except]).each { self.class.flag(it, node_id) }
      end

      # Flags, for one robot, every node in another robot's working memory
      #
      # @param from_id [Integer] Source robot
      # @param to_id [Integer] Destination robot
      # @param options [TransferOptions]
      # @return [Integer] Number of nodes transferred
      def transfer(from_id, to_id, options)
        ledger = self.class
        node_ids = ledger.node_ids_for(from_id)
        node_ids.each { ledger.flag(to_id, it) }
        ledger.release([from_id]) if options.clear_source
        node_ids.size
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
