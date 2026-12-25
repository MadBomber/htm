# frozen_string_literal: true

require 'forwardable'

class HTM
  class RobotGroup
    # The robots in a RobotGroup, by name, in two rosters: active robots
    # answer and remember; passive robots stand by for failover. Creates the
    # HTM instance for each robot it enrolls.
    class Membership
      extend Forwardable

      # Maximum token budget for each member's working memory
      # @return [Integer]
      attr_reader :max_tokens

      # @!method active?(robot_name)
      #   @return [Boolean] true if robot_name is an active member
      def_delegator :@active, :key?, :active?

      # @!method passive?(robot_name)
      #   @return [Boolean] true if robot_name is a passive member
      def_delegator :@passive, :key?, :passive?

      # @!method active_robot_names
      #   @return [Array<String>] Names of the active members
      def_delegator :@active, :keys, :active_robot_names

      # @!method passive_robot_names
      #   @return [Array<String>] Names of the passive members
      def_delegator :@passive, :keys, :passive_robot_names

      # @return [String, nil] namespace of every member
      attr_reader :namespace

      # @param max_tokens [Integer] Working memory size for each new member
      # @param namespace [String, nil] Namespace of every member (nil: the current one)
      def initialize(max_tokens:, namespace: nil)
        @max_tokens = max_tokens
        @namespace  = namespace
        @active     = {} # name => HTM instance
        @passive    = {} # name => HTM instance
      end

      # Enrolls a new active member
      #
      # @param robot_name [String]
      # @return [HTM] The member's HTM instance
      # @raise [ArgumentError] if robot_name is already a member
      def add_active(robot_name) = enroll(@active, robot_name)

      # Enrolls a new passive member
      #
      # @param robot_name [String]
      # @return [HTM] The member's HTM instance
      # @raise [ArgumentError] if robot_name is already a member
      def add_passive(robot_name) = enroll(@passive, robot_name)

      # Removes a member and clears its working memory flags in the database
      #
      # @param robot_name [String]
      # @return [Integer, nil] Number of working memory flags cleared, or nil if not a member
      def remove(robot_name)
        htm = @active.delete(robot_name) || @passive.delete(robot_name)
        return unless htm

        WorkingMemoryLedger.release([htm.robot_id])
      end

      # Moves a passive member to the active roster
      #
      # @param robot_name [String]
      # @return [HTM] The member's HTM instance
      # @raise [ArgumentError] if robot_name is not a passive member
      def promote(robot_name)
        raise ArgumentError, "#{robot_name} is not a passive member" unless passive?(robot_name)

        @active[robot_name] = @passive.delete(robot_name)
      end

      # Moves an active member to the passive roster
      #
      # @param robot_name [String]
      # @return [HTM] The member's HTM instance
      # @raise [ArgumentError] if robot_name is not active or is the last active member
      def demote(robot_name)
        raise ArgumentError, "#{robot_name} is not an active member" unless active?(robot_name)
        raise ArgumentError, 'Cannot demote last active robot' if @active.length == 1

        @passive[robot_name] = @active.delete(robot_name)
      end

      # Promotes the first passive member to active
      #
      # @return [String] Name of the promoted robot
      # @raise [RuntimeError] if there are no passive members
      def failover!
        raise 'No passive robots available for failover' if @passive.empty?

        standby_name = @passive.keys.first
        promote(standby_name)

        HTM.logger.info "Failover: #{standby_name} promoted to active"
        standby_name
      end

      # @param robot_name [String]
      # @return [Boolean] true if robot_name is an active or passive member
      def member?(robot_name) = active?(robot_name) || passive?(robot_name)

      # @return [Array<Integer>] Database IDs of all members, active first
      def member_ids = all.values.map(&:robot_id)

      # @return [Hash{String => HTM}] All members by name, active first
      def all = @active.merge(@passive)

      # The member that acts for the group: the originator when it is a
      # member, otherwise the first active member
      #
      # @param originator [String, nil] Preferred member name
      # @return [HTM]
      # @raise [RuntimeError] if there are no active members
      def primary(originator = nil)
        raise 'No active robots in group' if @active.empty?

        all[originator] || @active.values.first
      end

      # @return [HTM, nil] The first active member, else the first passive one
      def first_member = @active.values.first || @passive.values.first

      # @param robot_id [Integer] Robot to leave out
      # @return [Array<HTM>] Every member except the one with robot_id
      def others(robot_id) = all.values.reject { it.robot_id == robot_id }

      # @param robot_name [String]
      # @return [HTM] The member's HTM instance
      # @raise [ArgumentError] if robot_name is not a member
      def fetch!(robot_name)
        all[robot_name] or raise ArgumentError, "#{robot_name} is not a member"
      end

      private

      def enroll(roster, robot_name)
        raise ArgumentError, "#{robot_name} is already a member" if member?(robot_name)

        roster[robot_name] = HTM.new(robot_name: robot_name, working_memory_size: @max_tokens, namespace: @namespace)
      end
    end
  end
end
